# Intel 8086 Replica

Educational, incremental SystemVerilog reconstruction of the programmer-visible
8086 architecture, with a modern CMOS-oriented implementation path.

> **Status:** The documented M4 and bounded M5 executable subsets pass the
> repository regression and integrated lint checks. M5 is an accepted
> incremental milestone, not complete or cycle-accurate 8086 compatibility;
> it does not reproduce the original HMOS transistor layout.

## Implemented RTL

### Execution and architectural state

- 16-bit and 8-bit ALUs: ADD/ADC/SUB/SBB, logic, INC/DEC, CMP and TEST.
- Eight general registers with byte aliases, four segment registers, and masked
  FLAGS storage.
- Integrated M4 and M5 execution cores.

### Decode and addressing

- ModR/M extraction and 8086 base/index effective-address forms.
- Direct disp16, disp8/disp16, DS/SS defaults, segment overrides and 20-bit
  physical-address calculation.
- Bounded opcode decoder for the documented instruction subset.

### Bus Interface Unit

- Six-byte instruction prefetch FIFO and abstract READY-aware transaction controller.
- New M6 minimum-mode 8086 physical bus-cycle primitive: 20-bit address, 16-bit multiplexed AD bus, A19..A16/status multiplexing, BHE#, ALE, RD#, WR#, M/IO, DT/R and DEN#.
- Explicit T1/T2/T3/Tw/T4 sequencing with READY wait-state insertion and bidirectional AD bus drive.
- M6 bus primitive is currently a standalone cycle engine; odd-address word splitting and CPU/BIU arbitration are not yet integrated.
- M4/M5 retain their byte-wide abstract memory interface; they are not yet pin-level connected to the M6 bus.

### M5 integrated instruction subset

- Byte and word MOV/register/memory operations, including MOV r8,imm8.
- Byte/word ADD, SUB, CMP, AND, OR, XOR and immediate ALU groups.
- MOV Sreg,r/m16 and MOV r/m16,Sreg.
- General-register and segment-register PUSH/POP.
- Original 8086 PUSH SP behavior (the decremented SP is stored) and POP SP
  replacement behavior.
- Near relative CALL/RET, all 16 conditional short branches, LOOP/LOOPZ/LOOPNZ,
  JCXZ, NOP and HLT.
- Segment override prefixes and deterministic READY wait-state handling.

See [docs/M5_PLAN.md](docs/M5_PLAN.md) and
[docs/M4_INTEGRATION.md](docs/M4_INTEGRATION.md) for the supported subset and
verification boundaries.

## Verification

Run `make test` with Icarus Verilog and Python 3 installed. The suite includes
unit tests, integrated M4/M5 machine-code tests, FLAGS and arithmetic boundary
checks, stack and segment tests, and an independent Python reference-model
comparison for a focused arithmetic/stack program.

Run `make lint` with Verilator installed. GitHub Actions runs both targets on
pushes and pull requests.

## Not implemented / not claimed

- Full 8086 opcode coverage, exact instruction timings and complete
  interrupt/exception behavior.
- String instructions, shifts/rotates, multiply/divide, I/O and interrupt
  controller integration.
- Pin-accurate multiplexed bus behavior, exhaustive randomized differential
  validation against a full independent 8086 emulator, synthesis and
  physical-design signoff.

The original Intel 8086 used an HMOS/NMOS-family process. A SKY130
implementation would be a modern CMOS architectural reimplementation, not a
physical copy of the original chip.
