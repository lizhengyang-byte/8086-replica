# Verification strategy

## Required test layers

1. Unit tests: ALU, address generation, FIFO, register file, decoder.
2. Instruction tests: result, flags, memory side effects, IP behavior.
3. Differential tests against an independent 8086 reference emulator.
4. Bus tests: address, data, control pins, wait states, odd/even word accesses.
5. Integration tests: stack, interrupts, strings and I/O.
6. Formal checks: FIFO invariants and control invariants where practical.
7. ASIC checks: lint, synthesis, STA, reset review, DRC, LVS and antenna checks.

## ALU flags

CF is carry for addition and borrow for subtraction; PF is even parity of the low result byte; AF is carry/borrow between bits 3 and 4; ZF is zero; SF is bit 15; OF is signed overflow. Instruction-specific preservation (for example INC/DEC preserving CF) belongs in the execution layer.

## Current limitations

- No complete instruction execution.
- ALU flag semantics require expanded randomized testing.
- Prefetch FIFO is a storage primitive, not a timing-accurate BIU.
- No physical-design or silicon signoff has been performed.
