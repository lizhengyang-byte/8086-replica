# M4 — integrated instruction execution slice

## Included in this milestone

rtl/cpu8086_m4.sv connects the instruction prefetch FIFO, ModR/M decoder,
effective-address generator, bounded opcode decoder, ALU, FLAGS register and
an external byte-wide memory interface.

The implemented subset is:

- MOV r16,imm16 (B8..BF).
- Word register/register MOV, ADD, SUB, CMP, AND, OR and XOR.
- Word memory/register MOV in both directions, including effective-address forms.
- Word memory-destination ADD, SUB, CMP, AND, OR and XOR.
- Register INC/DEC (40..4F), NOP, short relative JMP (EB cb), and HLT.
- ES:, CS:, SS: and DS: segment override prefixes.

The effective-address block supports the 8086 16-bit base/index forms. The
integrated core consumes disp8 (sign-extended) and disp16 bytes and applies the
selected default or override segment to memory accesses.

## Memory interface and arbitration

The core exposes one byte-wide external memory port:

- mem_req: request active.
- mem_we: write when high, read when low.
- mem_addr: 20-bit byte address.
- mem_wdata / mem_rdata: byte payload.
- mem_ready: completes the current transfer when high.

Word memory operands are two little-endian byte transfers. The instruction
prefetcher fills the six-byte FIFO when it has space. Data operand transactions
take priority over instruction fetch; prefetch pauses during data transfers and
resumes afterward. A taken short jump flushes stale prefetched bytes and
restarts fetching at the branch target.

## Architectural limitations

This is an executable integration subset, not a complete 8086. It currently
supports word-sized ModR/M forms only. Byte-register execution, segment-register
load/store instructions, immediate-to-r/m groups, stack instructions, CALL/RET,
conditional branches, I/O, interrupts, string instructions, shifts/rotates,
multiply/divide and full prefix semantics remain outside this milestone.

The memory interface is a simplified byte transaction abstraction. It does not
model the original multiplexed AD bus, bus status pins, HOLD/HLDA arbitration,
minimum/maximum mode, exact wait-state timing or cycle-accurate instruction
timings. Segment registers reset to zero and are not yet writable by software.

## Verification

tb/tb_cpu8086_m4.sv runs two machine-code programs:

1. Immediate loads, register ADD, INC, short branch, NOP skipping and HLT.
2. Direct-address word store, memory-destination ADD (read-modify-write), and
   reload with little-endian byte ordering.

Run make test-m4 or the full make test suite with Icarus Verilog.
