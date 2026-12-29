# M4 — integrated instruction execution slice

## Included in this milestone

`rtl/cpu8086_m4.sv` connects the instruction prefetch FIFO, ModR/M decoder,
effective-address generator, bounded opcode decoder, ALU, FLAGS register and
an external byte-wide memory interface.

The core implements this verified-target subset:

- `MOV r16, imm16` (`B8..BF`)
- word register/register `MOV`, `ADD`, `SUB`, `CMP`, `AND`, `OR`, `XOR`
- word direct/effective memory `MOV r/m16,r16` and `MOV r16,r/m16`
- word memory-destination `ADD`, `SUB`, `CMP`, `AND`, `OR`, `XOR`
- register `INC` / `DEC` (`40..4F`)
- `NOP`, short relative `JMP` (`EB cb`), `HLT`
- segment override prefixes `ES:`, `CS:`, `SS:`, `DS:`

The effective-address module supports all 8086 16-bit base/index forms. The integrated core consumes the displacement bytes and uses the selected segment for memory operations.

## Memory interface

The core exposes one byte-wide external memory port:

- `mem_req`: request active
- `mem_we`: write when high, read when low
- `mem_addr`: 20-bit byte address
- `mem_wdata` / `mem_rdata`: byte payload
- `mem_ready`: completes the current transfer when high

Word memory operands are two little-endian byte transfers. The instruction prefetcher fills the six-byte FIFO when it has space. Data operand transactions take priority over prefetch requests; prefetch pauses while a data transfer is active and resumes afterward. A taken short jump flushes stale prefetched bytes and restarts fetch at the branch target.

## Architectural limitations

This is an executable integration slice, not a complete 8086. It currently supports word-sized forms only for ModR/M operations; byte-register execution, segment-register load/store instructions, immediate-to-r/m groups, stack instructions, CALL/RET, conditional branches, I/O, interrupts, string instructions, shifts/rotates, multiply/divide and complete prefix semantics remain outside this milestone.

The memory interface is a simplified byte transaction abstraction. It does not model the original multiplexed AD bus, bus status pins, HOLD/HLDA arbitration, minimum/maximum mode, exact wait-state timing, or cycle-accurate instruction timings. Segment registers reset to zero and are not yet writable by software.

## Verification

`tb/tb_cpu8086_m4.sv` runs two machine-code programs:
1. Immediate loads, register ADD, INC, short branch, NOP skipping and HLT.
2. Direct-address word store, memory-destination ADD (read-modify-write), and reload with little-endian byte ordering.

Run `make test-m4` or the full `make test` suite with Icarus Verilog.
