# M5 — byte execution and architectural expansion

## Implemented slices

1. Standalone 8-bit ALU (rtl/eu/alu8.sv) with 8086 FLAGS bit positions and directed tests (tb/tb_alu8.sv).
2. Separate integrated M5 core (rtl/cpu8086_m5.sv) with byte-width register and memory operations: byte MOV, ADD, SUB, CMP, AND, OR and XOR.
3. Byte register mapping for AL/CL/DL/BL and AH/CH/DH/BH, preserving the untouched half of the containing 16-bit register.
4. Immediate byte loads MOV r8,imm8 (B0-B7).
5. Segment-register transfers MOV Sreg,r/m16 and MOV r/m16,Sreg (8E/8C), including register and memory forms. Loading CS through 8E is rejected; segment override is used in the memory-transfer regression.

## Verification

- Standalone ALU8 tests are part of make test.
- Integrated byte-operation and immediate-byte tests are in tb/tb_cpu8086_m5.sv.
- Segment-register register/memory transfer tests and ES override coverage are in the same integrated testbench.
- Latest GitHub Actions run for the segment-transfer test commit is pending at time of writing; do not treat this slice as accepted until CI succeeds.

## Remaining work

1. Expand byte operations and immediate ALU groups (80/82).
2. Complete segment-register edge cases and segment-default behavior.
3. Implement PUSH/POP and CALL/RET with SS:SP stack addressing.
4. Implement conditional short branches and LOOP-family control flow.
5. Add more directed regression, bus wait-state coverage, and differential execution checks against a trusted 8086-compatible reference.

## Verification gates

- Every new primitive has a standalone test.
- Every new instruction family has integrated machine-code tests.
- Byte operations must preserve the untouched half of a 16-bit register.
- Byte memory operations must issue exactly one data-byte transaction.
- FLAGS must use 8-bit sign/overflow semantics for byte operations.
- M5 is not complete until all integrated regressions pass on CI and the supported subset is documented precisely.
