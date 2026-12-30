# M5 — byte execution and architectural expansion

## Implemented slices

1. Standalone 8-bit ALU (rtl/eu/alu8.sv) with 8086 FLAGS bit positions and directed tests (tb/tb_alu8.sv).
2. Separate integrated M5 core (rtl/cpu8086_m5.sv) with byte-width register and memory operations: byte MOV, ADD, SUB, CMP, AND, OR and XOR.
3. Byte register mapping for AL/CL/DL/BL and AH/CH/DH/BH, preserving the untouched half of the containing 16-bit register.
4. Immediate byte loads MOV r8,imm8 (B0-B7).
5. Segment-register transfers MOV Sreg,r/m16 and MOV r/m16,Sreg (8E/8C), including register and memory forms. Loading CS through 8E is rejected; segment override is exercised by regression.
6. Immediate ALU groups: 80/82 byte r/m immediate, 81 word r/m with imm16, 83 word r/m with sign-extended imm8. Supported group selectors: ADD, OR, ADC, SBB, AND, SUB, XOR and CMP.
7. General-register PUSH/POP (50-5F), using SS:SP, little-endian word transfers and stack pointer updates.
8. Near relative CALL (E8) and near RET (C3), including return-IP stack storage and prefetch flush on control transfer.
9. All 16 conditional short branches (70-7F), plus LOOP/LOOPZ/LOOPNZ and JCXZ.

## Verification

- make test includes standalone ALU8 and integrated M4/M5 regressions.
- tb_cpu8086_m5 covers byte register/memory operations, immediate byte loads, segment transfers, immediate ALU groups, PUSH/POP, near CALL/RET, conditional branches, LOOP/JCXZ and memory wait states.
- The integrated regression and existing module tests passed on GitHub Actions for commit 822308958a37bf280e1e025e7f7121b52d68f100.
- Regression failures encountered during development were fixed before this verification point; earlier failed runs must not be treated as acceptance evidence.

## Remaining work before M5 acceptance

1. Expand segment-register stack forms (PUSH/POP segment registers) and cover architectural edge cases such as POP SP and PUSH SP semantics.
2. Add broader directed coverage for FLAGS, byte/word arithmetic boundaries, segment defaults, prefix interactions and wait-state behavior.
3. Add differential execution checks against an independent 8086-compatible reference model/emulator.
4. Document the exact supported opcode subset and unsupported encodings; run full regression and lint on the final M5 commit.

## Verification gates

- Every new primitive has a standalone test where appropriate.
- Every new instruction family has integrated machine-code tests.
- Byte operations preserve the untouched half of a 16-bit register.
- Byte memory operations issue exactly one data-byte transaction.
- FLAGS use byte-width sign/overflow semantics for byte operations.
- M5 is not complete until the final integrated regression and lint pass on CI, differential checks are recorded, and the supported subset is documented precisely.