# M5 — byte execution and architectural expansion

## Implemented slices

1. Standalone 8-bit ALU (rtl/eu/alu8.sv) with 8086 FLAGS bit positions and directed tests (tb/tb_alu8.sv).
2. Separate integrated M5 core (rtl/cpu8086_m5.sv) with byte-width register and memory operations: byte MOV, ADD, SUB, CMP, AND, OR and XOR.
3. Byte register mapping for AL/CL/DL/BL and AH/CH/DH/BH, preserving the untouched half of the containing 16-bit register.
4. Immediate byte loads MOV r8,imm8 (B0-B7).
5. Segment-register transfers MOV Sreg,r/m16 and MOV r/m16,Sreg (8E/8C), including register and memory forms. Loading CS through 8E is rejected; segment override is exercised by regression.
6. Immediate ALU groups: 80/82 byte r/m immediate, 81 word r/m with imm16, 83 word r/m with sign-extended imm8. Supported group selectors: ADD, OR, ADC, SBB, AND, SUB, XOR and CMP.
7. General-register PUSH/POP (50-5F), using SS:SP, little-endian word transfers and stack pointer updates. PUSH SP follows the original 8086 behavior and stores the decremented SP; POP SP replaces SP with the popped word.\n8. Segment-register PUSH/POP: PUSH ES/CS/SS/DS (06/0E/16/1E) and POP ES/CS/SS/DS (07/0F/17/1F), using SS:SP. Opcode 0F is treated as POP CS for this 8086 target.\n9. Near relative CALL (E8) and near RET (C3), including return-IP stack storage and prefetch flush on control transfer.\n10. All 16 conditional short branches (70-7F), plus LOOP/LOOPZ/LOOPNZ and JCXZ.
8. Near relative CALL (E8) and near RET (C3), including return-IP stack storage and prefetch flush on control transfer.
9. All 16 conditional short branches (70-7F), plus LOOP/LOOPZ/LOOPNZ and JCXZ.

## Verification

- `make test` runs all unit and integrated regressions, then invokes
  `tests/reference_model.py` after the M5 testbench has emitted an architectural
  state snapshot.
- `tb_cpu8086_m5.sv` covers byte and word register/memory operations, immediate
  ALU groups, segment-register moves and stack operations, PUSH SP / POP SP,
  near CALL/RET, conditional branches, LOOP/JCXZ, and memory wait states.
- The independent Python model executes a separately written instruction
  interpreter for a focused machine-code program and compares AX/BX/CX/DX,
  SP/BP/SI/DI, IP, segment registers, FLAGS, and selected stack-memory bytes.
  It is a focused differential gate, not yet a complete 8086 ISA oracle.
- The ALU8/ALU16 directed tests cover carry, borrow, auxiliary carry, parity,
  zero/sign, and signed overflow boundaries. FLAGS storage tests cover the
  writable mask and reserved bits.

## Remaining limitations

- Differential execution currently covers a focused stack/arithmetic program;
  randomized full-subset differential coverage and a second independent
  emulator oracle remain future work.
- READY is validated through deterministic wait-state insertion, not exhaustive
  randomized timing schedules or pin-accurate bus timing.
- Complete 8086 instruction coverage, interrupts, string operations, I/O,
  cycle-accurate timing, and physical-design signoff are out of scope.

## M5 acceptance gates

- Segment and general-register stack operations pass integrated machine-code
  tests, including original 8086 PUSH SP and POP SP behavior.
- Byte/word arithmetic and FLAGS boundary tests pass.
- Segment override/default addressing and READY wait-state tests pass.
- The independent reference-model comparison passes.
- The final GitHub Actions run reports both `make test` and `make lint`
  successful on the same commit.
