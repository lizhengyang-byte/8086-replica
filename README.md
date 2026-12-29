# Intel 8086 Replica

Educational, incremental SystemVerilog reconstruction of the programmer-visible 8086 architecture, with a modern CMOS-oriented implementation path.

> **Status: M4 integrated execution subset implemented; full 8086 compatibility remains in progress.** This is not a complete or cycle-accurate 8086 and does not reproduce the original HMOS transistor layout.

## Implemented RTL

### Execution and architectural state
- 16-bit ALU: ADD/ADC/SUB/SBB, logic, INC/DEC, CMP and TEST.
- Eight general registers with byte aliases, four segment registers, and masked FLAGS storage.
- A word-register micro-operation execution datapath.

### M2 — decode and addressing
- ModR/M extraction and displacement classification.
- 8086 base/index effective-address forms, direct disp16, disp8/disp16, DS/SS defaults, segment override and 20-bit physical address.
- Bounded opcode decoder for selected MOV, ADD, SUB, CMP, AND, OR, XOR, register INC/DEC, NOP, short JMP and HLT encodings.

### M3 — Bus Interface Unit
- Six-byte instruction prefetch FIFO.
- Abstract READY-aware T1/T2/T3/Tw/T4 transaction controller.
- Segmented 20-bit physical-address calculation.

### M4 — integrated core
- rtl/cpu8086_m4.sv: integrated fetch/decode/execute controller with IP updates and a six-byte prefetch queue.
- Supports MOV r16,imm16, selected word register/register and memory/register operations, register INC/DEC, NOP, short relative JMP, HLT, and segment-override prefixes.
- Byte-wide external memory interface; word transfers use two little-endian byte transactions.
- Data memory requests take priority over instruction prefetch. Taken short branches flush stale prefetched bytes.
- See docs/M4_INTEGRATION.md for the exact supported subset and limitations.

## Verification

Run make test with Icarus Verilog installed. The suite includes unit tests for the ALU, address calculation, prefetch FIFO, register file, FLAGS, ModR/M, effective address, opcode decoder, BIU and integrated M4 programs. GitHub Actions runs the same test target on pushes and pull requests.

M4 is an executable integration subset, not complete 8086 compatibility. The external memory interface is an abstract byte transaction port, not a pin-accurate multiplexed 8086 bus.

## Not implemented yet

- Full 8086 opcode coverage, exact instruction timings and complete interrupt/exception behavior.
- Byte-register execution and software-writable segment registers.
- Stack, CALL/RET, conditional branches, string instructions, shifts/rotates, multiply/divide, I/O and interrupt-controller integration.
- Cycle-accurate external bus signals, differential validation against independent 8086 references, synthesis and physical-design signoff.

The original Intel 8086 used an HMOS/NMOS-family process. A SKY130 implementation would be a modern CMOS architectural reimplementation, not a physical copy of the original chip.
