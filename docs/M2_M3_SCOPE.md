# M2/M3 implementation scope

## M2 — decode and effective address
- ModR/M field extraction, register-direct vs memory form, direct [disp16], disp8/disp16 classification.
- Eight 8086 base/index addressing forms, 16-bit offset wrap, DS/SS defaults and segment override.
- Scoped opcode decode for selected MOV, ADD, SUB, CMP, AND, OR, XOR, register INC/DEC, NOP, short JMP and HLT.

## M3 — EU and BIU blocks
- Word-register micro-operation datapath for MOV, ALU, INC and DEC using the register bank and FLAGS.
- Abstract READY-aware T1/T2/T3/Tw/T4 bus transaction controller.
- Six-byte prefetch FIFO retained as a separate primitive.

## Known limits
These blocks are not a complete CPU integration. A core sequencer must fetch instruction bytes, parse prefixes/ModR/M/displacements/immediates, issue micro-operations, update IP, sequence memory operands, arbitrate prefetch/data bus cycles and flush the queue on control transfers. The current opcode subset is not full 8086 compatibility. The bus controller is not a pin-accurate multiplexed AD bus model. Byte-mode EU operations and full memory read-modify-write are not implemented.

The EA module expects displacement already extended to 16 bits: sign-extend disp8 in the caller; pass disp16 unchanged.
