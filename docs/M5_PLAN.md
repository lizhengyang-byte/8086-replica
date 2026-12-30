# M5 — byte execution and architectural expansion

## Current status

M5 has started. The first implementation slice adds an 8-bit ALU primitive (rtl/eu/alu8.sv) with the same FLAGS bit positions as the existing 16-bit ALU, plus a directed regression (tb/tb_alu8.sv) included in make test.

This ALU primitive is not yet connected to the CPU execution path. The M5 integration work must not be considered complete until byte-register and byte-memory instructions execute correctly through the integrated core.

## Planned implementation order

1. Integrate byte-width decode and ALU selection into the CPU.
2. Implement AL/CL/DL/BL and AH/CH/DH/BH register reads and masked writes.
3. Implement byte MOV and byte ADD/SUB/CMP/AND/OR/XOR for register and memory operands, including one-byte memory transactions and correct 8-bit flags.
4. Add MOV segment-register forms and writable segment-register state, with CS writes constrained to architecturally valid control-transfer behavior.
5. Add PUSH/POP and CALL/RET with SS:SP stack addressing.
6. Add conditional short branches and LOOP-family control flow with FLAGS tests.
7. Add broader directed regression, wait-state regression, and differential execution checks against a trusted 8086-compatible reference.

## Verification gates

- Every new primitive has a standalone test.
- Every new instruction family has integrated machine-code tests.
- Byte operations must preserve the untouched half of a 16-bit register.
- Byte memory operations must issue exactly one data-byte transaction.
- FLAGS must use 8-bit sign/overflow semantics for byte operations.
- M5 is not complete until make test passes on CI and the supported subset is documented precisely.
