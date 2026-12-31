# Roadmap

- [x] M0: repository scaffold, ALU, segmented-address helper and six-byte prefetch FIFO.
- [x] M1: architectural register bank and FLAGS storage.
- [x] M2: ModR/M decode, effective-address generation and bounded opcode decode.
- [x] M3: micro-operation EU datapath and abstract READY-aware BIU transaction controller.
- [x] M4: integrated fetch/decode/execute subset, IP updates, segment override prefixes, register ALU operations, short JMP, HLT, word memory operations and prefetch/data arbitration.
- [x] M5: bounded byte/word execution subset, segment-register transfers and stack operations, near CALL/RET, conditional short branches, LOOP-family control flow, focused independent differential check, and integrated M4/M5 Verilator lint accepted. This is not complete 8086 compatibility.
- [ ] M6: pin-accurate bus protocol, cycle timing, synthesis and physical-design exploration. The minimum-mode bridge and pin-level wrapper now cover READY waits, aligned word coalescing, unaligned word splitting, two-cycle INTA, LOCK#, and HOLD/HLDA release; exact timing, upper-pin status, and complete arbitration remain open.
  Current coverage also includes segment-relative word wrap and back-to-back
  T4-to-T1 queued transfers; exact setup/hold timing and complete arbitration
  remain open.
  The earlier standalone `biu_bus_interface_8086` primitive and its focused
  regression are retained as a supplemental reference target; the integrated
  `cpu8086_pin`/`pin_bus_8086` path is authoritative.
- [ ] M7: PDK signoff and shuttle/tapeout feasibility.

M4 is an integrated executable subset, not full 8086 compatibility. M5 remains a bounded compatibility subset and must not be described as a complete 8086 implementation.

The integrated core now models the original reset entry at `FFFF:0000`
(physical address `FFFF0h`). `RESET_CS` remains overridable for focused
behavioral regression scenarios that intentionally boot at `0000:0000`.
