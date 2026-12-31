# Opcode coverage

The original 8086 defines 235 of the 256 one-byte opcodes. The integrated core
handles every defined opcode and rejects the remaining encodings with
`illegal_opcode`.

## Reserved encodings

- `60-6F` (all sixteen bytes)
- `C0`, `C1`, `C8`, `C9`
- `F1`

These 21 encodings have no 8086 instruction and must assert `illegal_opcode`.
`C8`/`C9` and `C0`/`C1` are 80186 additions, not valid on this target.

## Defined encoding groups

- `00-3F`: ALU and accumulator-immediate forms, segment PUSH/POP, DAA/DAS/AAA/AAS.
- `40-4F`: INC/DEC r16.
- `50-5F`: PUSH/POP r16.
- `70-7F`: conditional short branches.
- `80-8F`: immediate ALU, TEST, XCHG, MOV, LEA, segment MOV, POP r/m.
- `90-9F`: XCHG AX,r16, CBW/CWD, far CALL, WAIT, PUSHF/POPF/SAHF/LAHF.
- `A0-AF`: moffs MOV, string operations, TEST accumulator immediate.
- `B0-BF`: MOV immediate.
- `C2-CF`: RET, LES/LDS, MOV r/m immediate, RET far, INT3/INT/INTO/IRET.
- `D0-DF`: shift/rotate, AAM/AAD, SALC, XLAT, ESC.
- `E0-EF`: LOOP/JCXZ, IN/OUT, CALL/JMP, short/near/far JMP.
- `F0-FF`: prefixes, HLT, flag control, F6/F7 and FE/FF groups.

## ModR/M group validation

- `8F /0`: POP r/m; `/1-/7` are illegal.
- `F6/F7 /0,/2,/3,/4,/5,/6,/7`: TEST, NOT, NEG, MUL, IMUL, DIV, IDIV; `/1` is illegal.
- `FE /0,/1`: INC/DEC r/m8; `/2-/7` are illegal.
- `FF /0,/1,/2,/3,/4,/5,/6`: INC, DEC, CALL near, CALL far, JMP near, JMP far,
  PUSH; `/7` is illegal.
- `8E /0,/2,/3`: load ES/SS/DS from r/m16; `/1` (load CS) is illegal.

## Audit gate

`tests/opcode_audit.py` extracts every opcode literal and range referenced by
`rtl/cpu8086_m5.sv` and `rtl/decode/instruction_decoder_8086.sv`, then verifies
all 235 defined opcodes are present and no reserved encoding is handled.

```sh
make test-opcode-audit
# or
python3 tests/opcode_audit.py
```

This is a static coverage gate. Behavioral machine-code coverage lives in
`tb/tb_cpu8086_m5.sv` and the independent reference/differential checks.
