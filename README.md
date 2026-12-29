# Intel 8086 Replica

Educational, incremental SystemVerilog reconstruction of the programmer-visible 8086 architecture, with a modern CMOS-oriented implementation path.

> **Status: M2/M3 RTL building blocks implemented; full CPU integration and verification remain in progress.** This is not a complete or cycle-accurate 8086. It does not reproduce the original HMOS transistor layout.

## Implemented RTL

### Execution Unit / architectural state
- 16-bit ALU with arithmetic, logic, INC/DEC, CMP and TEST operations.
- Eight general registers with byte aliases, four segment registers and masked FLAGS storage.
- Word-register micro-operation datapath for MOV, ALU, INC and DEC.

### M2 — decode and addressing
- ModR/M extraction and displacement classification.
- Eight base/index effective-address forms, direct [disp16], DS/SS default segment rules and segment override.
- Bounded opcode decoder for selected MOV, ADD, SUB, CMP, AND, OR, XOR, register INC/DEC, NOP, short JMP and HLT.

### M3 — Bus Interface Unit
- Six-byte prefetch FIFO primitive.
- Abstract READY-aware T1/T2/T3/Tw/T4 bus transaction controller.
- Segmented 20-bit physical address calculation.

## Verification

Run `make test` with Icarus Verilog installed, or `make lint` with Verilator. Directed testbenches cover the ALU, segmented address, prefetch FIFO, register file, FLAGS, ModR/M, effective address, opcode decode and BIU controller. GitHub Actions runs `make test` on pushes and pull requests.

**Important:** RTL and testbench sources have been committed, but a successful simulator/CI run is still required before calling the implementation verified. The EU consumes micro-operations and is not yet connected to a full instruction-fetch/decode/execute sequencer. The BIU controller is abstract and not pin-accurate.

## Not implemented / next milestones

- Integrated instruction stream fetch, prefix handling, IP updates and prefetch/data-bus arbitration.
- Full 8086 opcode coverage, exact instruction timings and complete interrupt behavior.
- Byte-mode execution, full memory read-modify-write, stack and control-transfer sequencing.
- Cycle-accurate multiplexed external bus and validation against independent 8086 reference suites.
- Synthesis, place-and-route, timing closure, DRC/LVS and tapeout signoff.

The original Intel 8086 used an HMOS/NMOS-family process. A SKY130 implementation would be a modern CMOS architectural reimplementation, not a physical copy of the original chip.
