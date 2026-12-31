# Intel 8086 Replica

Educational, incremental SystemVerilog reconstruction of the programmer-visible
8086 architecture, with a modern CMOS-oriented implementation path.

> **Status:** The documented M4 and expanded M5 executable subsets pass the
> repository regression. M5 now covers the official 8086 opcode map plus
> abstract I/O and interrupt behavior, but remains architectural rather than
> cycle-accurate or pin-accurate; it does not reproduce the original HMOS
> transistor layout.
> An initial M6 wrapper adds a minimum-mode `ALE`/`BHE#`/`AD[15:0]` bus
> interface; exact original timing and physical implementation remain open.

## Implemented RTL

### Execution and architectural state

- 16-bit and 8-bit ALUs: ADD/ADC/SUB/SBB, logic, INC/DEC, CMP and TEST.
- Eight general registers with byte aliases, four segment registers, and masked
  FLAGS storage.
- Integrated M4 and M5 execution cores.

### Decode and addressing

- ModR/M extraction and 8086 base/index effective-address forms.
- Direct disp16, disp8/disp16, DS/SS defaults, segment overrides and 20-bit
  physical-address calculation.
- Bounded opcode decoder for the documented instruction subset.

### Bus Interface Unit

- Six-byte instruction prefetch FIFO.
- Abstract READY-aware T1/T2/T3/Tw/T4 transaction controller.
- Minimum-mode HOLD/HLDA bus arbitration that releases memory and I/O after
  the current bus transaction (including both byte cycles of an odd-address
  word), floats multiplexed address/data and control pins after HLDA, and
  resumes when HOLD is removed.
- Active-low INTA# interrupt-acknowledge bus cycles for maskable INTR: two
  full T1-T4 cycles precede the vector-table read; INTA# is active in T2/T3/Tw,
  BHE# is low in the first INTA T1, and the controller-supplied vector is
  latched from `AD[7:0]` on the second cycle.
- Byte-wide core transaction interface with word metadata. The pin bridge
  coalesces aligned words into one two-lane cycle and splits unaligned words
  into two little-endian byte cycles. Data accesses take priority over
  instruction prefetch.
- Minimum-mode pin bridge with `ALE`, `BHE#`, multiplexed `AD[15:0]`,
  `A16/S3`-`A19/S6`, `M/IO#`, `DT/R#`, `DEN#`, `RD#`, `WR#`, and READY wait
  states.
  Aligned word reads/writes use both byte lanes; superseded prefetch reads are
  canceled before stale data reaches the core.
- Internal LOCK state blocks HOLD through the following locked instruction.
  `lock_n` is exposed as a verification sideband; it is not a physical pin in
  minimum mode (package pin 29 is WR# in minimum mode and LOCK in maximum mode).
- A separate `biu_bus_interface_8086` T1/T2/T3/Tw/T4 primitive and
  focused test are retained as a standalone reference target
  (`make test-m6-bus`); the integrated `cpu8086_pin` path above remains
  authoritative and does not instantiate this older primitive.

### M5 integrated instruction subset

- Byte and word MOV/register/memory operations, including MOV r8,imm8.
- MOV r/m8/16,imm8/16 and accumulator immediate ALU forms.
- MOV AL/AX,[moffs16] and MOV [moffs16],AL/AX.
- Byte/word ADD, SUB, CMP, AND, OR, XOR and immediate ALU groups.
- ADC and SBB register/memory forms.
- TEST r/m8/16 against register or immediate operands, XCHG r/m8/16 and
  XCHG AX,r16, and LEA r16,m.
- MOV Sreg,r/m16 and MOV r/m16,Sreg.
- General-register, segment-register and r/m16 PUSH/POP, plus INC/DEC r/m8/16.
- Shift/rotate r/m8/16 by one or by CL: ROL/ROR/RCL/RCR/SHL/SHR/SAR.
- MUL/IMUL/DIV/IDIV r/m8/16 with divide-error trapping, and LDS/LES far
  pointer loads.
- String instructions MOVS/CMPS/STOS/LODS/SCAS for byte and word operands,
  including REP/REPE/REPNE, the direction flag, and interrupt sampling between
  REP iterations with resume at the REP prefix after IRET.
- PUSHF/POPF, LAHF/SAHF, CBW/CWD, TEST#-controlled WAIT, and flag-control CLC/STC/CMC/CLD/STD/
  CLI/STI.
- XLAT and BCD adjustment DAA/DAS/AAA/AAS/AAM/AAD; AAM with a zero divisor
  raises divide error through vector 0.
- Original 8086 PUSH SP behavior for both `54h` and `FF /6` (the decremented
  SP is stored) and POP SP replacement behavior.
- Near relative CALL/RET (including RET imm16), all 16 conditional short
  branches, LOOP/LOOPZ/LOOPNZ, JCXZ, NOP and HLT.
- Near relative JMP rel16 and indirect CALL/JMP r/m16 and m16:16 forms,
  covering the FF group near and far control-transfer opcodes.
- Far JMP/CALL/RET, including RET far imm16, with CS:IP pointer loads and
  return-address stack handling.
- I/O transfers IN/OUT for immediate and DX port addresses, byte and word
  operands through the abstract port bus.
- Software interrupts INT imm8, INT3, and INTO with vector-table dispatch,
  FLAGS/CS/IP stack frames, and IRET state restoration.
- Maskable external interrupts (INTR) with an external vector input and
  edge-triggered NMI using vector 2; divide error dispatches to vector 0.
  Single-step trapping (TF) dispatches to vector 1 and defers one instruction
  after POPF or IRET sets TF. Maskable INTR uses two INTA# cycles to sample the
  vector. NMI is not blocked by the MOV SS/POP SS interrupt inhibit.
- LOCK prefix tracking and ESC coprocessor-escape decoding, including the bus
  read for memory operands while leaving CPU architectural state unchanged.
- Undocumented 8086 SALC (D6) sets AL from CF without changing FLAGS.
- Segment override prefixes and deterministic READY wait-state handling.

See [docs/M5_PLAN.md](docs/M5_PLAN.md),
[docs/M4_INTEGRATION.md](docs/M4_INTEGRATION.md),
and [docs/M6_CONFORMANCE_MATRIX.md](docs/M6_CONFORMANCE_MATRIX.md) for the
implemented subset, bus conformance matrix and verification boundaries.

## Verification

Run `make test` with Icarus Verilog and Python 3 installed. The suite includes
unit tests, integrated M4/M5 machine-code tests, FLAGS and arithmetic boundary
checks, stack and segment tests, and an independent Python reference-model
comparison for a focused arithmetic/stack program. A seeded randomized
differential check (`tests/random_differential.py`) compares byte and word ALU
operations, ModR/M memory addressing, memory transfers, taken/not-taken short
branches, shifts, multiply/divide, flags, and the stack against an independent
Python interpreter across multiple seeds.
`tb_pin_bus_8086` checks multiplexed read/write timing and wait states, and
`tb_inta_cycle_8086` checks the two INTA# cycles with READY wait states.
`tb_cpu8086_pin` boots a program through the pins and services an INTR vector
from `AD[7:0]`, checks aligned/unaligned word cycle counts, checks the LOCK verification
sideband during a locked read-modify-write, and checks HOLD/HLDA bus release,
resume and deferral across an odd-address word transfer.
The core and pin tests also verify that active-low `TEST#` suspends and releases
WAIT, including interrupt return to the re-executed WAIT instruction.
`make test-opcode-audit` runs `tests/opcode_audit.py`, which statically verifies
all 235 defined 8086 opcodes are handled and the 21 reserved encodings are not.

Run `make lint` with Verilator installed. GitHub Actions runs both targets on
pushes and pull requests.

## Not implemented / not claimed

- Exhaustive opcode-coverage validation, exact instruction timings, and
  complete interrupt/exception timing behavior.
- Phase-accurate I/O and interrupt-controller handshakes and validation
  against physical programmable interrupt-controller devices.
- Exact phase/half-cycle 8086 multiplexed-bus timing, full package-mode pin
  multiplexing, BIU/EU prefetch overlap and complete bus arbitration.
- Exhaustive randomized differential validation against a complete independent
  8086 emulator, FPGA synthesis/timing closure, ASIC PPA and physical-design
  signoff. The current randomized
  check covers byte/word ALU, ModR/M memory, shifts, multiply/divide, short
  branches, flags and stack behavior.

The original Intel 8086 used an HMOS/NMOS-family process. A SKY130
implementation would be a modern CMOS architectural reimplementation, not a
physical copy of the original chip.
