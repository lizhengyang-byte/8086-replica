#!/usr/bin/env python3
"""Independent architectural reference for the focused M5 differential program.

This intentionally does not share RTL decode/state-machine code. It interprets
only the documented instruction sequence emitted by tb_cpu8086_m5 and compares
all visible registers, FLAGS, and selected stack-memory bytes.
"""
from pathlib import Path

MASK = 0xFFFF
memory = [0] * 0x10000
program = [
    0xBC, 0x00, 0x02,       # MOV SP,0200h
    0xB8, 0xFF, 0x7F,       # MOV AX,7FFFh
    0xB9, 0x01, 0x00,       # MOV CX,1
    0x01, 0xC8,             # ADD AX,CX
    0x50,                   # PUSH AX
    0x5B,                   # POP BX
    0x54,                   # PUSH SP (8086 stores decremented SP)
    0x5A,                   # POP DX
    0xBC, 0x00, 0x02,       # MOV SP,0200h
    0x5C,                   # POP SP (loaded value replaces SP)
    0xF4,                   # HLT
]
for address, value in enumerate(program):
    memory[address] = value
memory[0x0200] = 0x56
memory[0x0201] = 0x34

# AX,CX,DX,BX,SP,BP,SI,DI; encoding follows the 8086 ModR/M register order.
gpr = [0] * 8
ip = 0
flags = 0xf002
halted = False

def fetch8():
    global ip
    value = memory[ip]
    ip = (ip + 1) & MASK
    return value

def set_add_flags(a, b, result):
    global flags
    value = result & MASK
    flags = 0xf002
    flags |= int(result > MASK)                    # CF
    flags |= ((~((value & 0xFF).bit_count()) & 1) << 2)    # PF: even parity low byte
    flags |= (int((a & 0xF) + (b & 0xF) > 0xF) << 4)
    flags |= (int(value == 0) << 6)
    flags |= (((value >> 15) & 1) << 7)
    flags |= (int((~(a ^ b) & (a ^ value) & 0x8000) != 0) << 11)

while not halted:
    opcode = fetch8()
    if 0xB8 <= opcode <= 0xBF:
        lo, hi = fetch8(), fetch8()
        gpr[opcode - 0xB8] = lo | (hi << 8)
    elif 0x50 <= opcode <= 0x57:
        index = opcode - 0x50
        gpr[4] = (gpr[4] - 2) & MASK
        value = gpr[4] if index == 4 else gpr[index]
        address = gpr[4]
        memory[address] = value & 0xFF
        memory[(address + 1) & MASK] = value >> 8
    elif 0x58 <= opcode <= 0x5F:
        index = opcode - 0x58
        address = gpr[4]
        value = memory[address] | (memory[(address + 1) & MASK] << 8)
        if index == 4:
            gpr[4] = value
        else:
            gpr[index] = value
            gpr[4] = (gpr[4] + 2) & MASK
    elif opcode == 0x01:
        modrm = fetch8()
        if modrm >> 6 != 3:
            raise AssertionError("reference program unexpectedly uses memory ModR/M")
        src = (modrm >> 3) & 7
        dst = modrm & 7
        a, b = gpr[dst], gpr[src]
        total = a + b
        gpr[dst] = total & MASK
        set_add_flags(a, b, total)
    elif opcode == 0xF4:
        halted = True
    else:
        raise AssertionError(f"unsupported opcode in reference program: {opcode:02X}")

# Match the RTL's AX,BX,CX,DX,SP,BP,SI,DI output order.
ordered = [gpr[0], gpr[3], gpr[1], gpr[2], gpr[4], gpr[5], gpr[6], gpr[7],
           ip, 0, 0, 0, 0, flags]
expected = [f"{value:04x}" for value in ordered]
expected += [f"{memory[address]:02x}" for address in (0x01FE, 0x01FF, 0x0200, 0x0201)]

snapshot = Path("build/m5_rtl_state.txt")
if not snapshot.exists():
    raise SystemExit("missing RTL snapshot: run make test-m5 first")
actual = snapshot.read_text(encoding="ascii").split()
if actual != expected:
    raise SystemExit(
        "M5 differential mismatch\n"
        f" expected: {' '.join(expected)}\n"
        f" actual:   {' '.join(actual)}"
    )
print("PASS: independent M5 reference-model differential check")
