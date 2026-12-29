# Intel 8086 Replica

Educational, incremental SystemVerilog reconstruction of the programmer-visible 8086 architecture, with a modern CMOS-oriented implementation path.

> **Status: M4 integrated execution subset implemented; full 8086 compatibility remains in progress.** This is not a complete or cycle-accurate 8086. It does not reproduce the original HMOS transistor layout.

## Implemented RTL blocks

### Execution Unit / architectural state
- `rtl/eu/alu16.sv: 16-bit ALU operations including ADD/ADC/SUB/SBB, logic, INC/DEC, CMP and TEST.
- `rtl/eu/register_file_8086.sv`: eight 16-bit general registers, byte aliases and four segment registers.
- `rtl/eu/flags_register.sv`: FLAGS storage with writable-bit mask and reserved-bit behavior.
- `rtl/eu/eu_execution_unit.sv`: micro-operation datapath for word-register MOV, ALU, INC and DEC operations.

### Decode and addressing (M2)
- `rtl/decode/modrm_decoder.sv`: ModR/M field extraction, direct-address and displacement classification.
- `rtl/decode/effective_address_8086.sv: 8086 base/index addressing, disp8/disp16 addition, DS/SS defaults, segment override and 20-bit physical address.
- `rtl/decode/instruction_decoder_8086.sv`: scoped decoder for selected MOV, ADD, SUB, CMP, AND, OR, XOR, register INC/DEC, NOP, short JMD and HLT encodings.

### Bus Interface Unit (M3)
- `rtl/biu/segmented_address.sv: segment:offset physical address calculation.
- `rtl/biu/prefetch_queue.sv`: six-byte FIFO primitive.
- `rtl/biu/biu_bus_controller.sv`: abstract T1/T2/T3/Tw/T4 request controller with READY wait states.

### M4 — integrated core
- `rtl/cpu8086_m4.sv`: integrated fetch/decode/execute controller with six-byte prefetch, IP updates, segment override prefixes, register operations, short JMP, HLT, and word memory operations.
- Byte-wide external memory interface with little-endian word transfers.
- Data accesses take priority over instruction prefetch; taken short branches flush stale queue contents.
- Current executable subset and limitations are documented in `docs/M4_INTEGRATION.md`.

## Verification

Run `make test` with Icarus Verilog installed, or `make lint` with Verilator. Directed testbenches cover the ALU, address calculation, prefetch queue, register file, FLAGS, ModR/M, effective address, opcode decode, BIU controller and integrated M4 programs. CI is configured in `.github/workflows/rtl.yml`.

M4 now has a real integrated instruction-fetch/decode/execute path for a bounded subset. Its byte-wide memory interface arbitrates data accesses ahead of instruction prefetch. The separate BIU controller remains an abstract transaction model, not a pin-accurate multiplexed 8086 bus implementation.

## Not implemented / next milestones
- Full 8086 opcode coverage, exact instruction timings and full exception/interrupt behavior.
- Byte-register execution, software-writable segment registers and complete prefix semantics.
- Stack, CALL`/RET, conditional branches, string instructions, shifts/rotates, multiply/divide, I/O and interrupt controller integration.
- Cycle-accurate 8086 external bus signals and validation against hardware/reference test suites.
- Synthesis, place-and-route, timing closure, DBC/LVS and tapeout signoff.

The original Intel 8086 used an HMOS/NMOS-family process. A SKY130 implementation would be a modern CMOS architectural reimplementation, not a physical copy of the original chip.