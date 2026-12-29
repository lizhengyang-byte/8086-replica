# Development roadmap

## M0 — repository and primitive scaffold
- [x] Repository initialized
- [x] ALU, segmented address, six-byte FIFO primitives
- [x] Directed testbench sources

## M1 — architectural state (in progress)
- [x] General-register bank with AH/AL aliases
- [x] Segment-register bank
- [x] Masked FLAGS storage
- [ ] Run all directed tests in Icarus Verilog and Verilator
- [ ] Add randomized ALU reference-model tests

## M2 — instruction front end
- [ ] ModR/M decode
- [ ] 8086 effective-address generation, including default segment selection
- [ ] Prefix and instruction-length handling
- [ ] Decoder for a deliberately bounded first instruction subset

## M3 — execution and bus interface
- [ ] EU datapath and instruction control
- [ ] BIU bus-cycle state machine
- [ ] Six-byte queue integration and branch flush behavior
- [ ] Interrupt, reset, and wait-state model

## M4 — compatibility and validation
- [ ] Architectural reference tests against an independent 8086 emulator
- [ ] Instruction-by-instruction regression suite
- [ ] Bus timing and edge-case tests
- [ ] Document unsupported/undefined behavior

## M5 — ASIC exploration
- [ ] Synthesis baseline and area/timing reports
- [ ] Select and pin a PDK/toolchain
- [ ] Floorplan, place/route, DRC/LVS
- [ ] Signoff review before any shuttle submission

The original 8086 used an HMOS/NMOS process. A modern CMOS shuttle implementation is an architectural reimplementation, not a transistor-for-transistor reconstruction.
