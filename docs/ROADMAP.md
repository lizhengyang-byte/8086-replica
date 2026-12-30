# Roadmap

- [x] M0: repository scaffold, ALU, segmented-address helper and six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decode, effective-address generation and bounded opcode decode.
- [x] M3: micro-operation EU datapath and abstract READY-aware BIU transaction controller.
- [x] M4: integrated fetch/decode/execute subset, IP updates, segment override prefixes, register ALU operations, short JMP, HLT, word memory operations and prefetch/data arbitration.
- [ ] M5 (in progress): byte operations, writable segment registers, stack/control flow, conditional branches, broader opcode coverage and differential tests. First slice: standalone 8-bit ALU and directed ALU8 regression.
- [ ] M6: pin-accurate bus protocol, cycle timing, synthesis and physical-design exploration.
- [ ] M7: PDK signoff and shuttle/tapeout feasibility.

M4 is an integrated executable subset, not full 8086 compatibility.
