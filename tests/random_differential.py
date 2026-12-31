#!/usr/bin/env python3
"""Randomized differential test for the M5 integrated core.

This generates a seeded straight-line machine-code program from a focused
word-operand subset, executes it with an independent Python interpreter, then
compares the final architectural state against the synthesizable RTL by
generating and running a small Icarus testbench.

The interpreter is intentionally written without sharing RTL decode/state code;
it is a separate architectural oracle for the covered subset. It is not yet a
complete 8086 ISA oracle.
"""

import os
import random
import shutil
import subprocess
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(REPO, "build")

RTL = [
    "rtl/eu/alu8.sv",
    "rtl/eu/alu16.sv",
    "rtl/eu/shift_rotate.sv",
    "rtl/eu/register_file_8086.sv",
    "rtl/eu/flags_register.sv",
    "rtl/eu/eu_execution_unit.sv",
    "rtl/biu/segmented_address.sv",
    "rtl/biu/prefetch_queue.sv",
    "rtl/biu/biu_bus_controller.sv",
    "rtl/decode/modrm_decoder.sv",
    "rtl/decode/effective_address_8086.sv",
    "rtl/decode/instruction_decoder_8086.sv",
    "rtl/cpu8086_m4.sv",
    "rtl/cpu8086_m5.sv",
]

ADD, ADC, SUB, SBB, AND, OR, XOR, CMP = 0, 1, 2, 3, 4, 5, 6, 10
DATA_START = 0x0400
DATA_END = 0x0BFF
DATA_SIZE = DATA_END - DATA_START + 1


def even_parity_byte(value):
    bits = bin(value & 0xFF).count("1")
    return 1 - (bits & 1)


def alu_value(op, lhs, rhs, carry_in, bits):
    """Return (result, cf, pf, af, zf, sf, of) for an 8/16-bit ALU operation."""
    mask = (1 << bits) - 1
    sign_bit = 1 << (bits - 1)
    lhs &= mask
    rhs &= mask
    value = 0
    cf = af = of = 0

    if op == ADD:
        wide = lhs + rhs
        value = wide & mask
        cf = (wide >> bits) & 1
        of = 1 if ((~(lhs ^ rhs)) & (lhs ^ value)) & sign_bit else 0
        af = 1 if ((lhs & 0xF) + (rhs & 0xF)) > 0xF else 0
    elif op == ADC:
        wide = lhs + rhs + carry_in
        value = wide & mask
        cf = (wide >> bits) & 1
        of = 1 if ((~(lhs ^ rhs)) & (lhs ^ value)) & sign_bit else 0
        af = 1 if ((lhs & 0xF) + (rhs & 0xF) + carry_in) > 0xF else 0
    elif op in (SUB, CMP):
        value = (lhs - rhs) & mask
        cf = 1 if lhs < rhs else 0
        signed_lhs = lhs - (mask + 1) if lhs & sign_bit else lhs
        signed_rhs = rhs - (mask + 1) if rhs & sign_bit else rhs
        signed = signed_lhs - signed_rhs
        of = 1 if signed < -sign_bit or signed > sign_bit - 1 else 0
        af = 1 if (lhs & 0xF) < (rhs & 0xF) else 0
    elif op == SBB:
        rhs_with_carry = rhs + carry_in
        value = (lhs - rhs_with_carry) & mask
        cf = 1 if lhs < rhs_with_carry else 0
        signed_lhs = lhs - (mask + 1) if lhs & sign_bit else lhs
        signed_rhs = rhs - (mask + 1) if rhs & sign_bit else rhs
        signed = signed_lhs - signed_rhs - carry_in
        of = 1 if signed < -sign_bit or signed > sign_bit - 1 else 0
        af = 1 if (lhs & 0xF) < ((rhs & 0xF) + carry_in) else 0
    elif op == AND:
        value = lhs & rhs
    elif op == OR:
        value = lhs | rhs
    elif op == XOR:
        value = lhs ^ rhs

    zf = 1 if value == 0 else 0
    sf = (value >> (bits - 1)) & 1
    pf = even_parity_byte(value)
    return value, cf, pf, af, zf, sf, of


def alu_word(op, lhs, rhs, carry_in):
    return alu_value(op, lhs, rhs, carry_in, 16)


def inc_word(a):
    value = (a + 1) & 0xFFFF
    of = 1 if a == 0x7FFF else 0
    af = 1 if (a & 0xF) == 0xF else 0
    return value, even_parity_byte(value), af, 1 if value == 0 else 0, (value >> 15) & 1, of


def dec_word(a):
    value = (a - 1) & 0xFFFF
    of = 1 if a == 0x8000 else 0
    af = 1 if (a & 0xF) == 0 else 0
    return value, even_parity_byte(value), af, 1 if value == 0 else 0, (value >> 15) & 1, of


def condition_true(flags, condition):
    carry = (flags >> 0) & 1
    parity = (flags >> 2) & 1
    zero = (flags >> 6) & 1
    sign = (flags >> 7) & 1
    overflow = (flags >> 11) & 1
    conditions = [
        overflow,
        1 - overflow,
        carry,
        1 - carry,
        zero,
        1 - zero,
        carry | zero,
        (1 - carry) & (1 - zero),
        sign,
        1 - sign,
        parity,
        1 - parity,
        sign ^ overflow,
        1 - (sign ^ overflow),
        zero | (sign ^ overflow),
        (1 - zero) & (1 - (sign ^ overflow)),
    ]
    return bool(conditions[condition])


def shift_one(op, value, bits, carry_in):
    mask = (1 << bits) - 1
    sign_bit = 1 << (bits - 1)
    value &= mask
    if op == 0:  # ROL
        carry_out = 1 if value & sign_bit else 0
        result = ((value << 1) | carry_out) & mask
        overflow = ((result >> (bits - 1)) & 1) ^ carry_out
    elif op == 1:  # ROR
        carry_out = value & 1
        result = (value >> 1) | (carry_out << (bits - 1))
        overflow = ((result >> (bits - 1)) & 1) ^ ((result >> (bits - 2)) & 1)
    elif op == 2:  # RCL
        carry_out = 1 if value & sign_bit else 0
        result = ((value << 1) | carry_in) & mask
        overflow = ((result >> (bits - 1)) & 1) ^ carry_out
    elif op == 3:  # RCR
        carry_out = value & 1
        result = (value >> 1) | (carry_in << (bits - 1))
        overflow = ((result >> (bits - 1)) & 1) ^ ((result >> (bits - 2)) & 1)
    elif op in (4, 6):  # SHL and its documented 8086 /6 alias
        carry_out = 1 if value & sign_bit else 0
        result = (value << 1) & mask
        overflow = ((result >> (bits - 1)) & 1) ^ carry_out
    elif op == 5:  # SHR
        carry_out = value & 1
        result = value >> 1
        overflow = (value >> (bits - 1)) & 1
    elif op == 7:  # SAR
        carry_out = value & 1
        result = (value >> 1) | (value & sign_bit)
        overflow = 0
    else:
        raise ValueError("unsupported shift operation")
    return result, carry_out, overflow & 1


def shift_by(op, value, bits, carry_in, count):
    result = value
    carry = carry_in
    for _ in range(count):
        if op == 6:
            op = 4
        result, carry, overflow = shift_one(op, result, bits, carry)
    return result, carry, overflow if count == 1 else 0


def signed_value(value, bits):
    sign_bit = 1 << (bits - 1)
    return value - (1 << bits) if value & sign_bit else value


def multiply_result(unsigned, bits, accumulator, operand):
    if bits == 8:
        if unsigned:
            product = (accumulator & 0xFF) * (operand & 0xFF)
            overflow = product > 0xFF
        else:
            product = signed_value(accumulator & 0xFF, 8) * signed_value(operand & 0xFF, 8)
            overflow = product != signed_value(product & 0xFF, 8)
        return product & 0xFFFF, None, 1 if overflow else 0

    if unsigned:
        product = accumulator * operand
        high = (product >> 16) & 0xFFFF
        overflow = high != 0
    else:
        product = signed_value(accumulator, 16) * signed_value(operand, 16)
        low = product & 0xFFFF
        overflow = product != signed_value(low, 16)
    product &= 0xFFFFFFFF
    return product & 0xFFFF, (product >> 16) & 0xFFFF, 1 if overflow else 0


def divide_result(unsigned, bits, accumulator, high_accumulator, operand):
    if bits == 8:
        dividend = accumulator if unsigned else signed_value(accumulator, 16)
        divisor = operand if unsigned else signed_value(operand, 8)
        if divisor == 0:
            return False, accumulator, high_accumulator
        magnitude = abs(dividend) // abs(divisor)
        quotient = -magnitude if (dividend < 0) != (divisor < 0) else magnitude
        remainder = dividend - quotient * divisor
        if unsigned:
            if quotient < 0 or quotient > 0xFF:
                return False, accumulator, high_accumulator
        elif quotient < -0x80 or quotient > 0x7F:
            return False, accumulator, high_accumulator
        result_ax = ((remainder & 0xFF) << 8) | (quotient & 0xFF)
        return True, result_ax, high_accumulator

    dividend = ((high_accumulator << 16) | accumulator)
    if not unsigned:
        dividend = signed_value(dividend, 32)
    divisor = operand if unsigned else signed_value(operand, 16)
    if divisor == 0:
        return False, accumulator, high_accumulator
    magnitude = abs(dividend) // abs(divisor)
    quotient = -magnitude if (dividend < 0) != (divisor < 0) else magnitude
    remainder = dividend - quotient * divisor
    if unsigned:
        if quotient < 0 or quotient > 0xFFFF:
            return False, accumulator, high_accumulator
    elif quotient < -0x8000 or quotient > 0x7FFF:
        return False, accumulator, high_accumulator
    return True, quotient & 0xFFFF, remainder & 0xFFFF


class Emulator:
    def __init__(self):
        # 8086 register order used by B8-BF, 40-4F, 50-5F and ModR/M.
        self.reg = [0] * 8
        self.segment = {"es": 0, "cs": 0, "ss": 0, "ds": 0}
        self.flags = 0xf002  # original 8086 high nibble and bit 1 read high
        self.mem = [0] * 0x10000
        self.initial_mem = None

    def set_flags_alu(self, cf, pf, af, zf, sf, of):
        new = (cf | (pf << 2) | (af << 4) | (zf << 6) | (sf << 7) | (of << 11))
        self.flags = (self.flags & ~0x08D5) | new

    def set_flags_incdec(self, pf, af, zf, sf, of):
        new = ((pf << 2) | (af << 4) | (zf << 6) | (sf << 7) | (of << 11))
        self.flags = (self.flags & ~0x08D4) | new

    def get_register(self, index, bits):
        if bits == 16:
            return self.reg[index]
        word = self.reg[index & 3]
        return (word >> (8 if index & 4 else 0)) & 0xFF

    def set_register(self, index, value, bits):
        if bits == 16:
            self.reg[index] = value & 0xFFFF
            return
        shift = 8 if index & 4 else 0
        mask = 0xFF << shift
        self.reg[index & 3] = (self.reg[index & 3] & ~mask) | ((value & 0xFF) << shift)

    def read_memory(self, address, bits):
        if bits == 8:
            return self.mem[address & 0xFFFF]
        low = self.mem[address & 0xFFFF]
        high = self.mem[(address + 1) & 0xFFFF]
        return low | (high << 8)

    def write_memory(self, address, value, bits):
        self.mem[address & 0xFFFF] = value & 0xFF
        if bits == 16:
            self.mem[(address + 1) & 0xFFFF] = (value >> 8) & 0xFF


def signed_displacement(value, byte_count):
    bits = byte_count * 8
    return value - (1 << bits) if value & (1 << (bits - 1)) else value


def encode_memory_operand(rng, emu, bits):
    """Choose a ModR/M memory form and return its encoding and effective address."""
    register_index = {"bx": 3, "bp": 5, "si": 6, "di": 7}
    maximum_address = DATA_END if bits == 8 else DATA_END - 1

    if rng.randrange(6) == 0:
        address = rng.randint(DATA_START, maximum_address)
        displacement = address.to_bytes(2, "little")
        return 0, 6, displacement, address, False

    while True:
        mode = rng.randrange(3)
        rm_field = rng.randrange(8)
        if mode == 0 and rm_field == 6:
            continue

        if mode != 0 and rm_field == 6:
            base = emu.reg[register_index["bp"]]
            use_stack = True
        else:
            tables = {
                0: ("bx", "si"),
                1: ("bx", "di"),
                2: ("bp", "si"),
                3: ("bp", "di"),
                4: ("si", None),
                5: ("di", None),
                7: ("bx", None),
            }
            first, second = tables[rm_field]
            base = emu.reg[register_index[first]]
            if second is not None:
                base = (base + emu.reg[register_index[second]]) & 0xFFFF
            use_stack = first == "bp"

        if mode == 0:
            address = base
            displacement = b""
        elif mode == 1:
            delta = rng.randint(-128, 127)
            address = (base + delta) & 0xFFFF
            displacement = bytes([delta & 0xFF])
        else:
            address = rng.randint(DATA_START, maximum_address)
            delta = (address - base) & 0xFFFF
            displacement = delta.to_bytes(2, "little")

        if DATA_START <= address <= maximum_address:
            return mode, rm_field, displacement, address, use_stack


def generate_program(seed, count=60):
    rng = random.Random(seed)
    emu = Emulator()
    prog = []

    for address in range(DATA_START, DATA_END + 1):
        emu.mem[address] = rng.randrange(256)
    emu.initial_mem = emu.mem.copy()

    # Initialize the stack pointer. General operations avoid SP so that PUSH/POP
    # are the only stack-pointer changes and the final stack stays in [0x1E0,0x200].
    prog += [0xBC, 0x00, 0x02]
    emu.reg[4] = 0x0200

    # Seed the address registers inside the data window so every ModR/M base
    # and index form can be selected without overlapping code or stack.
    for register in (3, 5, 6, 7):
        value = rng.randint(0x0400, 0x04FF)
        prog += [0xB8 + register, value & 0xFF, value >> 8]
        emu.reg[register] = value

    ops = [ADD, SUB, CMP, AND, OR, XOR, ADC, SBB]
    alu_opcodes = {
        ADD: (0x00, 0x02),
        ADC: (0x10, 0x12),
        SUB: (0x28, 0x2A),
        SBB: (0x18, 0x1A),
        AND: (0x20, 0x22),
        OR: (0x08, 0x0A),
        XOR: (0x30, 0x32),
        CMP: (0x38, 0x3A),
    }
    non_sp = [0, 1, 2, 3, 5, 6, 7]

    for _ in range(count):
        choices = ["alu", "mem_alu", "mov_imm", "mov_reg", "mem_mov",
                   "shift", "muldiv", "branch_skip", "inc", "dec", "push",
                   "pop", "nop"]
        kind = rng.choice(choices)

        if kind == "alu":
            dst = rng.choice(non_sp)
            src = rng.choice(non_sp)
            op = rng.choice(ops)
            modrm = 0xC0 | (src << 3) | dst
            if op == ADD:
                prog += [0x01, modrm]
            elif op == ADC:
                prog += [0x11, modrm]
            elif op == SUB:
                prog += [0x29, modrm]
            elif op == SBB:
                prog += [0x19, modrm]
            elif op == AND:
                prog += [0x21, modrm]
            elif op == OR:
                prog += [0x09, modrm]
            elif op == XOR:
                prog += [0x31, modrm]
            elif op == CMP:
                prog += [0x39, modrm]
            result, cf, pf, af, zf, sf, of = alu_word(op, emu.reg[dst], emu.reg[src], 1 if emu.flags & 1 else 0)
            if op != CMP:
                emu.reg[dst] = result
            emu.set_flags_alu(cf, pf, af, zf, sf, of)

        elif kind == "mov_imm":
            dst = rng.choice(non_sp)
            imm = rng.getrandbits(16)
            prog += [0xB8 + dst, imm & 0xFF, imm >> 8]
            emu.reg[dst] = imm

        elif kind == "mov_reg":
            dst = rng.choice(non_sp)
            src = rng.choice(non_sp)
            prog += [0x89, 0xC0 | (src << 3) | dst]
            emu.reg[dst] = emu.reg[src]

        elif kind == "mem_mov":
            bits = rng.choice((8, 16))
            mode, rm_field, displacement, address, _ = encode_memory_operand(rng, emu, bits)
            memory_to_register = rng.choice((False, True))
            if memory_to_register:
                dst = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                opcode = 0x8A if bits == 8 else 0x8B
                reg_field = dst
                value = emu.read_memory(address, bits)
                emu.set_register(dst, value, bits)
            else:
                src = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                opcode = 0x88 if bits == 8 else 0x89
                reg_field = src
                emu.write_memory(address, emu.get_register(src, bits), bits)
            modrm = (mode << 6) | (reg_field << 3) | rm_field
            prog += [opcode, modrm] + list(displacement)

        elif kind == "mem_alu":
            bits = rng.choice((8, 16))
            op = rng.choice(ops)
            mode, rm_field, displacement, address, _ = encode_memory_operand(rng, emu, bits)
            memory_destination = rng.choice((False, True))
            carry_in = 1 if emu.flags & 1 else 0
            if memory_destination:
                src = rng.randrange(8)
                opcode = alu_opcodes[op][0] + (0 if bits == 8 else 1)
                reg_field = src
                lhs = emu.read_memory(address, bits)
                rhs = emu.get_register(src, bits)
                if op != CMP:
                    result, cf, pf, af, zf, sf, of = alu_value(op, lhs, rhs, carry_in, bits)
                    emu.write_memory(address, result, bits)
            else:
                dst = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                opcode = alu_opcodes[op][1] + (0 if bits == 8 else 1)
                reg_field = dst
                lhs = emu.get_register(dst, bits)
                rhs = emu.read_memory(address, bits)
                result, cf, pf, af, zf, sf, of = alu_value(op, lhs, rhs, carry_in, bits)
                if op != CMP:
                    emu.set_register(dst, result, bits)
            if memory_destination and op == CMP:
                result, cf, pf, af, zf, sf, of = alu_value(op, lhs, rhs, carry_in, bits)
            emu.set_flags_alu(cf, pf, af, zf, sf, of)
            modrm = (mode << 6) | (reg_field << 3) | rm_field
            prog += [opcode, modrm] + list(displacement)

        elif kind == "shift":
            bits = rng.choice((8, 16))
            shift_op = rng.randrange(8)
            memory_operand = rng.choice((False, True))
            use_cl = rng.choice((False, False, True))
            count = rng.choice((0, 1, 2, 3, 7, 8, 9, 16, 17, 31, 32)) if use_cl else 1
            opcode = (0xD2 if bits == 8 else 0xD3) if use_cl else (
                0xD0 if bits == 8 else 0xD1
            )
            prefix = []
            if use_cl:
                emu.set_register(1, count, 8)
                prefix = [0xB1, count]
            if memory_operand:
                mode, rm_field, displacement, address, _ = encode_memory_operand(rng, emu, bits)
                value = emu.read_memory(address, bits)
                result, carry_out, overflow = shift_by(
                    shift_op, value, bits, 1 if emu.flags & 1 else 0, count
                )
                emu.write_memory(address, result, bits)
            else:
                mode = 3
                rm_field = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                displacement = b""
                value = emu.get_register(rm_field, bits)
                result, carry_out, overflow = shift_by(
                    shift_op, value, bits, 1 if emu.flags & 1 else 0, count
                )
                emu.set_register(rm_field, result, bits)
            if count != 0:
                emu.set_flags_alu(
                    carry_out,
                    even_parity_byte(result),
                    0,
                    1 if result == 0 else 0,
                    1 if result & (1 << (bits - 1)) else 0,
                    overflow,
                )
            modrm = (mode << 6) | (shift_op << 3) | rm_field
            prog += prefix + [opcode, modrm] + list(displacement)

        elif kind == "muldiv":
            bits = rng.choice((8, 16))
            operation = rng.randrange(4, 8)
            memory_operand = rng.choice((False, True))
            opcode = 0xF6 if bits == 8 else 0xF7
            if memory_operand:
                mode, rm_field, displacement, address, _ = encode_memory_operand(rng, emu, bits)
                operand = emu.read_memory(address, bits)
            else:
                mode = 3
                rm_field = rng.randrange(8)
                displacement = b""
                operand = emu.get_register(rm_field, bits)

            if operation in (4, 5):
                low, high, overflow = multiply_result(
                    operation == 4, bits, emu.reg[0], operand
                )
                emu.reg[0] = low
                if bits == 16:
                    emu.reg[2] = high
                emu.flags = (emu.flags & ~0x0801) | overflow | (overflow << 11)
            else:
                valid, new_ax, new_dx = divide_result(
                    operation == 6, bits, emu.reg[0], emu.reg[2], operand
                )
                if not valid:
                    continue
                emu.reg[0] = new_ax
                if bits == 16:
                    emu.reg[2] = new_dx

            modrm = (mode << 6) | (operation << 3) | rm_field
            prog += [opcode, modrm] + list(displacement)

        elif kind == "branch_skip":
            true_conditions = [condition for condition in range(16)
                               if condition_true(emu.flags, condition)]
            false_conditions = [condition for condition in range(16)
                                if not condition_true(emu.flags, condition)]
            taken = rng.choice((False, True))
            condition = rng.choice(true_conditions if taken else false_conditions)
            skip_kind = rng.choice(("nop", "inc", "dec", "mov_imm", "alu"))
            skip_bytes = []

            if skip_kind == "inc" or skip_kind == "dec":
                dst = rng.choice(non_sp)
                skip_bytes = [0x40 + dst if skip_kind == "inc" else 0x48 + dst]
                if not taken:
                    if skip_kind == "inc":
                        value, pf, af, zf, sf, of = inc_word(emu.reg[dst])
                    else:
                        value, pf, af, zf, sf, of = dec_word(emu.reg[dst])
                    emu.reg[dst] = value
                    emu.set_flags_incdec(pf, af, zf, sf, of)

            elif skip_kind == "mov_imm":
                bits = rng.choice((8, 16))
                dst = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                immediate = rng.getrandbits(bits)
                if bits == 8:
                    skip_bytes = [0xB0 + dst, immediate]
                else:
                    skip_bytes = [0xB8 + dst, immediate & 0xFF, immediate >> 8]
                if not taken:
                    emu.set_register(dst, immediate, bits)

            elif skip_kind == "alu":
                bits = rng.choice((8, 16))
                op = rng.choice(ops)
                dst = rng.randrange(8) if bits == 8 else rng.choice(non_sp)
                src = rng.randrange(8) if bits == 8 else rng.randrange(8)
                opcode = alu_opcodes[op][0] + (0 if bits == 8 else 1)
                modrm = 0xC0 | (src << 3) | dst
                skip_bytes = [opcode, modrm]
                if not taken:
                    carry_in = 1 if emu.flags & 1 else 0
                    lhs = emu.get_register(dst, bits)
                    rhs = emu.get_register(src, bits)
                    result, cf, pf, af, zf, sf, of = alu_value(op, lhs, rhs, carry_in, bits)
                    if op != CMP:
                        emu.set_register(dst, result, bits)
                    emu.set_flags_alu(cf, pf, af, zf, sf, of)

            else:
                skip_bytes = [0x90]

            prog += [0x70 + condition, len(skip_bytes)] + skip_bytes

        elif kind == "inc":
            dst = rng.choice(non_sp)
            prog += [0x40 + dst]
            value, pf, af, zf, sf, of = inc_word(emu.reg[dst])
            emu.reg[dst] = value
            emu.set_flags_incdec(pf, af, zf, sf, of)

        elif kind == "dec":
            dst = rng.choice(non_sp)
            prog += [0x48 + dst]
            value, pf, af, zf, sf, of = dec_word(emu.reg[dst])
            emu.reg[dst] = value
            emu.set_flags_incdec(pf, af, zf, sf, of)

        elif kind == "push":
            if emu.reg[4] <= 0x01E0:
                continue
            src = rng.choice(non_sp)
            prog += [0x50 + src]
            emu.reg[4] = (emu.reg[4] - 2) & 0xFFFF
            emu.mem[emu.reg[4]] = emu.reg[src] & 0xFF
            emu.mem[emu.reg[4] + 1] = (emu.reg[src] >> 8) & 0xFF

        elif kind == "pop":
            if emu.reg[4] >= 0x0200:
                continue
            dst = rng.choice(non_sp)
            prog += [0x58 + dst]
            value = emu.mem[emu.reg[4]] | (emu.mem[emu.reg[4] + 1] << 8)
            emu.reg[dst] = value
            emu.reg[4] = (emu.reg[4] + 2) & 0xFFFF

        else:
            prog += [0x90]  # NOP

    prog += [0xF4]  # HLT
    return prog, emu


def write_testbench(path, prog, emu, seed):
    initial_memory = emu.initial_mem.copy()
    for address, byte in enumerate(prog):
        initial_memory[address] = byte
    with open(os.path.join(BUILD, "rand_init.hex"), "w", encoding="ascii") as handle:
        handle.write("\n".join("%02x" % value for value in initial_memory) + "\n")
    with open(os.path.join(BUILD, "rand_expected.hex"), "w", encoding="ascii") as handle:
        data = emu.mem[DATA_START:DATA_END + 1]
        handle.write("\n".join("%02x" % value for value in data) + "\n")

    lines = []
    lines.append("// Generated by tests/random_differential.py seed=%d" % seed)
    lines.append("module tb_rand;")
    lines.append(" logic clk=0, reset_n=0;")
    lines.append(" logic mem_req, mem_we;")
    lines.append(" logic [19:0] mem_addr;")
    lines.append(" logic [1:0] mem_segment;")
    lines.append(" logic [7:0] mem_wdata, mem_rdata;")
    lines.append(" logic mem_ready, halted, illegal_opcode;")
    lines.append(" logic io_req, io_we;")
    lines.append(" logic [15:0] io_addr;")
    lines.append(" logic [7:0] io_wdata, io_rdata;")
    lines.append(" logic io_ready;")
    lines.append(" logic intr=0, nmi=0, test_n=0;")
    lines.append(" logic hold=0, hlda;")
    lines.append(" logic bus_lock;")
    lines.append(" logic inta_n;")
    lines.append(" logic mem_word_access,mem_word_second;")
    lines.append(" logic io_word_access,io_word_second;")
    lines.append(" logic [7:0] intr_vector=0;")
    lines.append(" logic stall_enable=1'b1;")
    lines.append(" integer wait_counter=0;")
    lines.append(" logic [15:0] ax,bx,cx,dx,sp,bp,si,di,ip,cs,ds,ss,es,flags;")
    lines.append(" logic [7:0] memory [0:65535];")
    lines.append(" logic [7:0] expected [0:%d];" % (DATA_SIZE - 1))
    lines.append(" logic [7:0] io_ports [0:65535];")
    lines.append(" integer i, cycles;")
    lines.append("")
    lines.append(" always #5 clk=~clk;")
    lines.append(" assign mem_ready = !stall_enable || (wait_counter==0);")
    lines.append(" assign mem_rdata = memory[mem_addr[15:0]];")
    lines.append(" assign io_ready = 1'b1;")
    lines.append(" assign io_rdata = io_ports[io_addr];")
    lines.append(" always @(posedge clk) begin")
    lines.append("  if (!reset_n) wait_counter<=0;")
    lines.append("  else if (stall_enable) begin")
    lines.append("   if (mem_req && mem_ready) wait_counter<=2;")
    lines.append("   else if (wait_counter>0) wait_counter<=wait_counter-1;")
    lines.append("  end")
    lines.append(" end")
    lines.append(" always @(posedge clk)")
    lines.append("  if (mem_req && mem_we && mem_ready)")
    lines.append("   memory[mem_addr[15:0]]<=mem_wdata;")
    lines.append(" always @(posedge clk)")
    lines.append("  if (io_req && io_we && io_ready)")
    lines.append("   io_ports[io_addr]<=io_wdata;")
    lines.append(" cpu8086_m5 #(.RESET_CS(16'h0000)) dut(.*);")
    lines.append(" task automatic reset_core;")
    lines.append("  begin")
    lines.append("   @(negedge clk); reset_n=1'b0;")
    lines.append("   repeat (3) @(negedge clk);")
    lines.append("   reset_n=1'b1;")
    lines.append("  end")
    lines.append(" endtask")
    lines.append(" initial begin")
    lines.append("  $readmemh(\"build/rand_init.hex\",memory);")
    lines.append("  $readmemh(\"build/rand_expected.hex\",expected);")
    lines.append("  reset_core();")
    lines.append("  cycles=0;")
    lines.append("  while (!halted && !illegal_opcode && cycles<20000) begin")
    lines.append("   @(negedge clk); cycles=cycles+1;")
    lines.append("  end")
    lines.append("  if (illegal_opcode) $fatal(1,\"random illegal IP=%h\",ip);")
    lines.append("  if (!halted) $fatal(1,\"random timeout IP=%h SP=%h\",ip,sp);")
    lines.append("  $display(\"RTL final ax=%04h bx=%04h cx=%04h dx=%04h sp=%04h bp=%04h si=%04h di=%04h flags=%04h\",")
    lines.append("   ax,bx,cx,dx,sp,bp,si,di,flags);")
    names = ["ax", "bx", "cx", "dx", "sp", "bp", "si", "di"]
    expected = [emu.reg[0], emu.reg[3], emu.reg[1], emu.reg[2], emu.reg[4], emu.reg[5], emu.reg[6], emu.reg[7]]
    for name, value in zip(names, expected):
        lines.append("  if (%s!==16'h%04x) $fatal(1,\"%s mismatch %%h\",%s);" % (name, value, name, name))
    lines.append("  if (flags!==16'h%04x) $fatal(1,\"flags mismatch %%h\",flags);" % emu.flags)
    lines.append("  for (i=0;i<%d;i=i+1)" % DATA_SIZE)
    lines.append("   if (memory[16'h%04x+i]!==expected[i])" % DATA_START)
    lines.append("    $fatal(1,\"data mismatch addr=%%h got=%%h expected=%%h\",16'h%04x+i,memory[16'h%04x+i],expected[i]);" % (DATA_START, DATA_START))
    for addr in range(0x01E0, 0x0200):
        lines.append("  if (memory[16'h%04x]!==8'h%02x) $fatal(1,\"mem[%04x] mismatch %%h\",memory[16'h%04x]);" % (addr, emu.mem[addr], addr, addr))
    lines.append("  $display(\"PASS tb_rand seed=%d\");" % seed)
    lines.append("  $finish;")
    lines.append(" end")
    lines.append("endmodule")
    with open(path, "w", encoding="utf-8") as handle:
        handle.write("\n".join(lines) + "\n")


def run_rtl(seed):
    tb = os.path.join(BUILD, "tb_rand.sv")
    out = os.path.join(BUILD, "tb_rand")
    iverilog = shutil.which("iverilog") or os.path.join(REPO, ".conda-env", "Library", "bin", "iverilog.exe")
    vvp = shutil.which("vvp") or os.path.join(REPO, ".conda-env", "Library", "bin", "vvp.exe")
    env = os.environ.copy()
    conda_bin = os.path.join(REPO, ".conda-env", "Library", "bin")
    if os.path.isdir(conda_bin):
        env["PATH"] = conda_bin + os.pathsep + env.get("PATH", "")
    cmd = [iverilog, "-g2012", "-Wall", "-s", "tb_rand", "-o", out] + [os.path.join(REPO, p) for p in RTL] + [tb]
    result = subprocess.run(cmd, cwd=REPO, env=env, capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stderr)
        return False, "iverilog failed"
    result = subprocess.run([vvp, out], cwd=REPO, env=env, capture_output=True, text=True)
    if result.returncode != 0:
        print(result.stdout)
        print(result.stderr)
        return False, "vvp failed"
    return True, result.stdout.strip()


def main():
    seeds = [int(argument) for argument in sys.argv[1:]] or [1]
    os.makedirs(BUILD, exist_ok=True)
    failed = []
    for seed in seeds:
        prog, emu = generate_program(seed)
        write_testbench(os.path.join(BUILD, "tb_rand.sv"), prog, emu, seed)
        ok, message = run_rtl(seed)
        print(message if message else ("FAIL seed=%d" % seed))
        if not ok or "PASS" not in message:
            failed.append(seed)
    if failed:
        print("FAILED seeds: %s" % ", ".join(str(seed) for seed in failed))
        sys.exit(1)


if __name__ == "__main__":
    main()
