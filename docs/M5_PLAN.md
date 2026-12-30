# M5 — byte execution and architectural expansion

## Implemented slices

1. Standalone 8-bit ALU with 8086 FLAGS bit positions and directed tests.
2. Separate integrated M5 core with byte register and memory operations: MOV,
   ADD, SUB, CMP, AND, OR and XOR.
3. Byte-register mapping for AL/CL/DL/BL and AH/CH/DH/BH, preserving the
   untouched half of the containing 16-bit register.
4. Immediate byte loads, MOV r8,imm8 (B0-B7).
5. Segment-register transfers MOV Sreg,r/m16 and MOV r/m16,Sreg (8E/8C),
   including register and memory forms. Loading CS through 8E is rejected.
6. Immediate ALU groups 80/82 (byte), 81 (word imm16), and 83 (word
   sign-extended imm8). Supported selectors: ADD, OR, ADC, SBB, AND, SUB,
   XOR and CMP.
7. General-register PUSH/POP (50-5F), using SS:SP and little-endian word
   transfers. Original 8086 PUSH SP stores the decremented SP; POP SP replaces
   SP with the popped word and does not apply a further increment.
8. Segment-register stack operations: PUSH ES/CS/SS/DS (06/0E/16/1E) and
   POP ES/CS/SS/DS (07/0F/17/1F), using SS:SP. Opcode 0F is POP CS on this
   8086 target.
9. Near relative CALL (E8) and near RET (C3), including return-IP stack storage
   and prefetch flush on control transfer.
10. All 16 conditional short branches (70-7F), plus LOOP/LOOPZ/LOOPNZ and JCXZ.

## Verification

- `make test` runs all unit and integrated regressions, then invokes
  `tests/reference_model.py` after the M5 testbench emits an architectural
  state snapshot.
- `tb_cpu8086_m5.sv` covers byte and word register/memory operations, immediate
  ALU groups, segment-register moves and stack operations, PUSH SP / POP SP,
  near CALL/RET, conditional branches, LOOP/JCXZ, and memory wait states.
- The independent Python model uses a separately written instruction
  interpreter for a focused machine-code program. It compares AX/BX/CX/DX,
  SP/BP/SI/DI, IP, segment registers, FLAGS, and selected stack-memory bytes.
  This is a focused differential gate, not a complete 8086 ISA oracle.
- ALU8/ALU16 directed tests cover carry, borrow, auxiliary carry, parity,
  zero/sign, and signed-overflow boundaries. FLAGS storage tests cover the
  writable mask and reserved bits.
- The integrated testbench inserts deterministic READY wait states. Segment
  override and default DS/SS address paths are exercised by machine-code tests.

## Remaining limitations

- Differential execution currently covers a focused arithmetic/stack program;
  randomized full-subset differential coverage and a second independent
  emulator oracle remain future work.
- READY is validated through deterministic wait-state insertion, not exhaustive
  randomized timing schedules or pin-accurate bus timing.
- Complete 8086 instruction coverage, interrupts, string operations, I/O,
  cycle-accurate timing, and physical-design signoff are out of scope.

## M5 acceptance result

<badge>Accepted bounded M5 subset</badge>

All defined M5 acceptance gates passed on commit `1ad07307fc7ab355e27167e186982536da280cf8`:

- Segment and general-register stack operations pass integrated machine-code
  tests, including original 8086 PUSH SP and POP SP behavior. POP CS is also
  tested for prefetch flush and restart at the new CS:IP.
- Byte/word arithmetic and FLAGS boundary tests pass.
- Segment override/default addressing and deterministic READY wait-state tests pass.
- The independent reference-model comparison passes.
- GitHub Actions run `52675921067` passed `make test` and strict integrated
  Verilator lint for both M5 and M4 tops on this commit. No Verilator warnings
  were emitted; only intentional unused-bit and open-pin diagnostics are
  excluded by the lint command.

Acceptance applies only to the documented bounded M5 instruction subset. It
is not a claim of complete 8086 ISA, cycle, pin, or physical compatibility.
