# Roadmap

- [x] M0: repository scaffold, ALU, segmented-address helper and six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decode, effective-address generation and bounded opcode decode.
- [x] M3: micro-operation EU datapath and abstract READY-aware BIU transaction controller.
- [x] M4: integrated fetch/decode/execute subset, IP updates, segment override prefixes, register ALU operations, short JMP, HLT, word memory operations and prefetch/data arbitration.
- [ ] M5 (in progress): byte ALU and byte register/memory operations, MOV r8,imm8, segment-register transfers, immediate ALU groups, general-register PUSH/POP, near CALL/RET, conditional short branches and LOOP-family control flow are implemented. Broader edge-case coverage, differential testing, final lint and final acceptance remain.
- [ ] M6: pin-accurate bus protocol, cycle timing, synthesis and physical-design exploration.
- [ ] M7: PDK signoff and shuttle/tapeout feasibility.

M4 is an integrated executable subset, not full 8086 compatibility. M5 remains a bounded compatibility subset and must not be described as a complete 8086 implementation.