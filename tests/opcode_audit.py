#!/usr/bin/env python3
"""Static 8086 opcode-coverage audit.

The original 8086 defines 235 of the 256 one-byte opcodes. The remaining 21
encodings are reserved/undefined and must assert illegal_opcode:
60-6F, C0, C1, C8, C9 and F1.

This audit extracts every opcode literal and inclusive range referenced in
`rtl/cpu8086_m5.sv` and `rtl/decode/instruction_decoder_8086.sv`, then checks
that each defined opcode has a static handler and that no undefined encoding is
accidentally handled. It is a coverage gate, not a replacement for behavioral
machine-code tests in `tb/tb_cpu8086_m5.sv`.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def defined_opcodes():
    illegal = set()
    illegal.update(range(0x60, 0x70))  # 60-6F
    illegal.update({0xC0, 0xC1, 0xC8, 0xC9, 0xF1})
    return {op for op in range(256) if op not in illegal}, illegal


def extract_cpu_opcodes(text):
    referenced = set()
    for line in text.splitlines():
        if "opcode" not in line:
            continue
        referenced.update(int(m.group(1), 16) for m in re.finditer(r"8'h([0-9a-fA-F]{2})", line))
        for m in re.finditer(
            r"opcode\s*(?:>=|>)\s*8'h([0-9a-fA-F]{2})\s*&&\s*opcode\s*(?:<=|<)\s*8'h([0-9a-fA-F]{2})",
            line,
        ):
            lo, hi = int(m.group(1), 16), int(m.group(2), 16)
            referenced.update(range(lo, hi + 1))
    return referenced


def extract_decoder_opcodes(text):
    return {int(m.group(1), 16) for m in re.finditer(r"8'h([0-9a-fA-F]{2})", text)}


def main():
    cpu = (ROOT / "rtl/cpu8086_m5.sv").read_text()
    decoder = (ROOT / "rtl/decode/instruction_decoder_8086.sv").read_text()
    referenced = extract_cpu_opcodes(cpu) | extract_decoder_opcodes(decoder)
    defined, undefined = defined_opcodes()

    missing = sorted(defined - referenced)
    accidental = sorted(referenced - defined)

    print(f"referenced opcodes: {len(referenced)}")
    print(f"defined opcodes:    {len(defined)}")
    print(f"undefined opcodes:  {len(undefined)}")
    if missing:
        print("MISSING defined opcode handlers: " + " ".join(f"{op:02X}" for op in missing))
    if accidental:
        print("ACCIDENTAL references to undefined opcodes: " + " ".join(f"{op:02X}" for op in accidental))

    if missing or accidental:
        print("AUDIT FAILED")
        return 1
    print("AUDIT PASSED: all defined 8086 opcodes are referenced; none of the 21 undefined encodings is handled.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
