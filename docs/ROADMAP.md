# Development roadmap

- [x] M0: repository scaffold, ALU, segmented address helper and six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decoder, effective-address generator and bounded opcode decoder.
- [x] M3 building blocks: word-register micro-operation EU datapath and abstract READY-aware BIU controller.
- [ ] M4: integrated fetch/decode/execute sequencer, IP/prefix handling, memory operand transactions and prefetch arbitration.
- [ ] M5: expand instruction coverage and differential architectural tests.
- [ ] M6: cycle-accurate bus model, synthesis and physical-design exploration.
- [ ] M7: PDK signoff and shuttle/tapeout feasibility.

M2/M3 completion means the listed standalone RTL building blocks exist; it does not mean a complete or verified 8086 CPU is operational.
