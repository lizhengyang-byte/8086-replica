# Supplemental M6 bus-cycle primitive

This module is retained from the original M6 development branch as an
independently testable bus-cycle primitive. The authoritative integrated
minimum-mode CPU path on `main` is `cpu8086_pin` with
`pin_bus_8086` and `inta_cycle_8086`; this standalone module is not wired
into that top-level wrapper.

## Interface

`biu_bus_interface_8086` latches one 20-bit address, 16-bit write datum,
memory/I/O selection, direction, byte-bank selection and upper-pin status.
It drives address during T1, drives write data during T2/T3/Tw, releases AD
for reads, samples READY in T3/Tw, and pulses `done` after T4.

## Verification

Run `make test-m6-bus`. The test covers address multiplexing, read/write
control polarity, I/O selection, upper-bank enable, read sampling, wait-state
insertion and completion.

## Limitations

This primitive is intentionally retained as a standalone reference/test
target. It is not the production CPU bus path and does not implement request
replacement, back-to-back bus cycles, odd-word splitting, HOLD/HLDA, INTA,
LOCK arbitration or the complete 8086 pin/status timing contract. Those
behaviors are handled or remain under verification in the integrated
`cpu8086_pin` path documented in `M6_BUS_PROTOCOL.md`.
