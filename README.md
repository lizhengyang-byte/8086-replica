# Intel 8086 Replica

An educational, incremental reimplementation of an Intel 8086-compatible CPU using SystemVerilog and modern CMOS-oriented ASIC flows.

> **Status: M0 scaffold.** This is not a complete or verified 8086 implementation. It does not claim transistor-level reproduction of the original HMOS silicon.

## Current scope
- 16-bit ALU building block
- 20-bit segmented-address helper
- Six-byte instruction prefetch FIFO primitive
- Basic testbench sources and CI workflow
- Architecture, verification, coding-style and roadmap notes
- CMOS inverter SPICE example

## Not implemented
Complete instruction decode/execute, architectural register/FLAGS semantics, full EU/BIU, cycle-accurate bus timing, full 8086 compatibility, original microcode reconstruction, and tapeout signoff.

The original 8086 used an HMOS/NMOS-family process. A SKY130 implementation would be a modern CMOS architectural reimplementation, not a physical copy of the original chip.

See `docs/ROADMAP.md` for milestones and `Makefile` for local commands.