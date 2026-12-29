# M1: Architectural register state

## General registers

The general-register index follows the 8086 ModR/M encoding: 000 AX, 001 CX, 010 DX, 011 BX, 100 SP, 101 BP, 110 SI, 111 DI. Byte-register encoding is AL, CL, DL, BL, AH, CH, DH, BH. The register file exposes two asynchronous 16-bit read ports, one byte read port, and a masked byte/word write port.

## Segment registers

The segment index is ES=0, CS=1, SS=2, DS=3. Segment state is separate from the general-register bank. IP is intentionally not stored in this module; it belongs with instruction-control state.

## FLAGS

The FLAGS block stores CF, PF, AF, ZF, SF, TF, IF, DF, OF. Bit 1 reads as one. Reserved bits read as zero. The write mask allows the caller to update selected architecturally writable bits.

## Integration constraints

These are isolated RTL primitives, not a complete execution datapath. Instruction-specific semantics (for example INC/DEC preserving CF, POPF behavior, interrupt shadowing, and privilege/undefined flag behavior) must be enforced by the instruction-control layer. Reset values are deterministic simulation choices and should not be interpreted as a claim about physical 8086 power-on state.
