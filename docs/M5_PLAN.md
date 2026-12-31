# M5 — byte execution and architectural expansion

## Implemented slices

1. Standalone 8-bit ALU with 8086 FLAGS bit positions and directed tests.
2. Separate integrated M5 core with byte register and memory operations: MOV,
   ADD, SUB, CMP, AND, OR and XOR.
3. Byte-register mapping for AL/CL/DL/BL and AH/CH/DH/BH, preserving the
   untouched half of the containing 16-bit register.
4. Immediate byte loads, MOV r8,imm8 (B0-B7).
5. Segment-register transfers MOV Sreg,r/m16 and MOV r/m16,Sreg (8E/8C),
   including register and memory forms. Loading CS through 8E is rejected.
6. Immediate ALU groups 80/82 (byte), 81 (word imm16), and 83 (word
   sign-extended imm8). Supported selectors: ADD, OR, ADC, SBB, AND, SUB,
   XOR and CMP.
7. General-register PUSH/POP (50-5F), using SS:SP and little-endian word
   transfers. Original 8086 PUSH SP stores the decremented SP for both
   encodings; POP SP replaces
   SP with the popped word and does not apply a further increment.
8. Segment-register stack operations: PUSH ES/CS/SS/DS (06/0E/16/1E) and
   POP ES/CS/SS/DS (07/0F/17/1F), using SS:SP. Opcode 0F is POP CS on this
   8086 target.
9. Near relative CALL (E8) and near RET (C3), including return-IP stack storage
   and prefetch flush on control transfer.
10. All 16 conditional short branches (70-7F), plus LOOP/LOOPZ/LOOPNZ and JCXZ.

## Verification

- `make test` runs all unit and integrated regressions, then invokes
  `tests/reference_model.py` after the M5 testbench emits an architectural
  state snapshot.
- `tb_cpu8086_m5.sv` covers byte and word register/memory operations, immediate
  ALU groups, segment-register moves and stack operations, PUSH SP / POP SP,
  near/far CALL/RET, conditional branches, LOOP/JCXZ, I/O port transfers,
  software and external interrupts/IRET, divide-error vector 0, LOCK/ESC
  decoding, and memory wait states.
- The independent Python model uses a separately written instruction
  interpreter for a focused machine-code program. It compares AX/BX/CX/DX,
  SP/BP/SI/DI, IP, segment registers, FLAGS, and selected stack-memory bytes.
  This is a focused differential gate, not a complete 8086 ISA oracle.
- ALU8/ALU16 directed tests cover carry, borrow, auxiliary carry, parity,
  zero/sign, and signed-overflow boundaries. FLAGS storage tests cover the
  writable mask and reserved bits.
- The integrated testbench inserts deterministic READY wait states. Segment
  override and default DS/SS address paths are exercised by machine-code tests.

## Remaining limitations

- Differential execution covers a focused arithmetic/stack program and a seeded
  randomized byte/word ALU, ModR/M memory, shift, multiply/divide,
  short-branch, flag and stack stream (`tests/random_differential.py`).
  Randomized coverage of the full instruction set and a complete independent
  emulator oracle remain future work.
- READY is validated through deterministic wait-state insertion, not exhaustive
  randomized timing schedules or pin-accurate bus timing.
- Exhaustive opcode-coverage validation, exact interrupt/exception timing, and
  pin-accurate INTA/I/O handshakes remain future work; the current model is
  still architectural rather than bus-accurate.
- Cycle-accurate timing and physical-design signoff remain future work.

## M5 acceptance result

<badge>Accepted bounded M5 subset</badge>

All defined M5 acceptance gates passed on commit `1ad07307fc7ab355e27167e186982536da280cf8`:

- Segment and general-register stack operations pass integrated machine-code
  tests, including original 8086 PUSH SP and POP SP behavior. POP CS is also
  tested for prefetch flush and restart at the new CS:IP.
- Byte/word arithmetic and FLAGS boundary tests pass.
- Segment override/default addressing and deterministic READY wait-state tests pass.
- The independent reference-model comparison passes.
- GitHub Actions run `52675921067` passed `make test` and strict integrated
  Verilator lint for both M5 and M4 tops on this commit. No Verilator warnings
  were emitted; only intentional unused-bit and open-pin diagnostics are
  excluded by the lint command.

Acceptance applies only to the documented bounded M5 instruction subset. It
is not a claim of complete 8086 ISA, cycle, pin, or physical compatibility.

## Post-M5 expansion

After the M5 acceptance gate, the integrated core was extended with additional
programmer-visible instruction slices, each covered by machine-code tests in
`tb/tb_cpu8086_m5.sv`:

- Flag control: CLC, STC, CMC, CLD, STD, CLI, STI.
- PUSHF, POPF, LAHF, SAHF, CBW, CWD, and WAIT controlled by active-low
  TEST#, including interrupt entry during a suspended WAIT and re-evaluation
  after IRET.
- XCHG AX,r16 and XCHG r/m8/16 with register or memory operands.
- TEST r/m8/16 and LEA r16,m.
- ADC and SBB register/memory forms.
- Accumulator immediate ALU forms: ADD, ADC, SUB, SBB, AND, OR, XOR, CMP and
  TEST against AL or AX.
- TEST r/m8/16 against an immediate operand (F6/F7 /0), with non-destructive
  FLAGS update for both register and memory destinations.
- MOV r/m8/16,imm8/16, INC/DEC r/m8/16, PUSH r/m16 and POP r/m16.
- NOT and NEG for r/m8/16.
- MOV AL/AX,[moffs16] and MOV [moffs16],AL/AX.
- Shift/rotate r/m8/16 by one or CL (ROL, ROR, RCL, RCR, SHL, SHR, SAR),
  including the /6 SAL/SHL alias and full eight-bit CL counts without the
  later 80186-style modulo-32 masking.
- MUL/IMUL/DIV/IDIV r/m8/16, trapping divide errors through vector 0, and
  LDS/LES far pointer loads.
- XLAT and BCD adjustment DAA/DAS/AAA/AAS/AAM/AAD; AAM with a zero divisor
  raises divide error through vector 0.
- Near RET imm16, which pops the return IP and then releases stack arguments.
- Near relative JMP rel16 and indirect CALL/JMP r/m16 and m16:16 forms,
  completing the FF group near and far control-transfer encodings.
- Far JMP/CALL/RET, including RET far imm16, covering CS:IP pointer loads,
  CS-first/IP-second far-call stack pushes, and prefetch invalidation.
- I/O transfers IN/OUT with zero-extended immediate and full 16-bit DX port
  addresses for byte and word operands, using a separate abstract I/O bus
  with READY gating.
- Software interrupts INT imm8, INT3, and INTO with interrupt-vector-table
  dispatch, FLAGS/CS/IP stack pushes, IF/TF clearing, and IRET restoration.
- External maskable INTR (using an abstract intr_vector input) and
  edge-triggered NMI vector 2 handling, including STI's one-instruction
  interrupt-recognition delay, prefix-safe instruction-boundary sampling,
  MOV SS/POP SS one-instruction interrupt inhibition, and HLT wake-up on
  INTR or NMI. REP string instructions sample interrupts between iterations
  and resume at the REP prefix after IRET; divide error dispatches to vector 0.
  NMI is not blocked by the MOV SS/POP SS inhibit.
- Single-step trapping (TF, FLAGS bit 8, vector 1) at instruction boundaries,
  with the original 8086 one-instruction deferral after POPF or IRET sets TF,
  and priority below NMI and INTR.
- Minimum-mode HOLD/HLDA bus arbitration: the core finishes the current byte
  transaction, releases the abstract memory and I/O buses, asserts HLDA while
  HOLD remains, and resumes bus activity when HOLD is removed.
- Maskable INTR acknowledgment uses two active-low INTA# cycles before the
  vector-table read. The external controller supplies the vector during the
  second INTA cycle; NMI and software interrupts bypass INTA.
- LOCK prefix tracking with a `bus_lock` indication held through the following
  instruction, plus ESC ModR/M/displacement decoding and the first-word memory
  read for memory operands while preserving CPU architectural state.
- Undocumented 8086 SALC (D6), which sets AL from CF without changing FLAGS.
- String instructions MOVS/CMPS/STOS/LODS/SCAS for byte and word operands,
  honoring DF, the REP/REPE/REPNE prefixes, and interrupt sampling between
  repetitions with resume at the REP prefix.
- Segment-relative word accesses step a 16-bit logical offset, so a word at
  offset `FFFFh` transfers its high byte at offset `0000h` of the same segment
  instead of incrementing the 20-bit physical address.

These additions reuse the same fetch, ModR/M, effective-address and
byte-wide memory transaction machinery. They remain architectural-subset
implementations and do not claim cycle-accurate or pin-accurate behavior.
