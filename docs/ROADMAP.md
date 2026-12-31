# Roadmap

- [x] M0: repository scaffold, ALU, segmented-address helper and six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decode, effective-address generation and bounded opcode decode.
- [x] M3: micro-operation EU datapath and abstract READY-aware BIU transaction controller.
- [x] M4: integrated fetch/decode/execute subset, IP updates, segment overrides, register ALU operations, short JMP, HLT, word memory operations and prefetch/data arbitration.
- [x] M5: expanded byte/word instruction subset, segment-register transfers and stack operations, near/far control flow, strings, shifts, multiply/divide, I/O, interrupt handling, focused independent differential checks and M4/M5 lint regression. This is still not complete 8086 compatibility.
- [ ] M6: minimum-mode external bus conformance. The pin wrapper now covers T1/T2/T3/Tw/T4 sequencing, address/data multiplexing, byte lanes, aligned word coalescing, odd-word splitting, READY waits, two-cycle INTA, first-cycle BHE behavior, and HOLD deferral across odd-word transfers. The core and directed tests pass; exact half-cycle timing, full physical pin mapping, and all-phase arbitration remain open. See [M6 conformance matrix](M6_CONFORMANCE_MATRIX.md).
- [ ] M7: BIU/EU microarchitecture fidelity (in progress). Standalone BIU RTL now includes aligned word/odd-byte prefetch scheduling, atomic six-byte queue, EU data-versus-prefetch arbitration, epoch-safe redirects, a minimum-mode physical pin adapter, and a composed physical BIU top. Directed tests cover transaction routing, data priority, queue order, ALE/AD/BHE#/RD#/WR# lane behavior, and physical word/odd-byte transfers against a tri-state memory model. The new physical BIU is not yet connected to the M5 execution core; EU/BIU migration, bus overlap under the real EU, instruction timing, and full M6 phase fidelity remain open. See [M7 architecture specification](M7_BIU_EU_ARCHITECTURE.md).
- [ ] M8: architectural completion and verification: remaining instruction/exception edge cases, full interrupt semantics, second independent emulator oracle, constrained-random differential testing, coverage closure and formal properties.
- [ ] M9: implementation feasibility: FPGA synthesis and timing closure, ASIC synthesis, PDK selection, clock/reset constraints, PPA, DFT, floorplan, place-and-route, STA, DRC/LVS and signoff.

## Acceptance policy

A milestone is accepted only when its documented tests and lint pass on the
same commit and the supported behavior is stated precisely. A source file,
opcode table entry or passing compile alone is not evidence of functional
compatibility.

The project is a modern CMOS architectural reimplementation of the programmer-
visible Intel 8086, not a physical reproduction of the original HMOS-III chip.
No tapeout or silicon-equivalence claim is made without a real PDK flow and
physical signoff evidence.

The integrated core models the original reset entry at FFFF:0000
(physical address FFFF0h). RESET_CS remains overridable for focused behavioral
regression scenarios that intentionally boot at 0000:0000.
