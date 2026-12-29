# Roadmap

- [x] M0: repository scaffold, ALU, segmented address helper, six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decode, effective-address generation and scoped opcode decode.
- [x] M3: micro-operation EU datapath and abstract READY-aware BIU bus controller.
- [x] M4 integration slice: instruction prefetch, bounded fetch/decode/execute FSM, IP updates, segment override prefixes, register ALU operations, short JMP, HLT, direct/effective memory word MOV/ALU transactions and prefetch/data arbitration.
- [ ] M5: byte operations, segment-register instructions, stack/control flow, conditional branches, broader opcode coverage and differential tests.
- [ ] M6: pin-accurate bus protocol, cycle timing, synthesis and physical-design exploration.
- [ ] M7: PDK signoff and shuttle/tapeout feasibility.

M4 is an integrated executable subset, not full 8086 compatibility.
