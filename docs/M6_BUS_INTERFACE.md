# M6 — pin-level 8086 bus interface

## Scope

M6 adds a separate minimum-mode 8086 external bus-cycle primitive while preserving M4/M5. The bus is 20-bit address and 16-bit multiplexed address/data: AD[15:0] and A19/S6..A16/S3, with BHE#/S7. The modeled control subset is ALE, RD#, WR#, M/IO, DT/R and DEN#.

## Bus sequence

- T1: drive address on AD[15:0] and A19..A16; assert ALE.
- T2: AD becomes data; assert read/write control and DEN#.
- T3: sample READY; if low, enter Tw.
- Tw: hold active controls until READY is sampled high.
- T4: deassert controls and complete the cycle.

`bank_enable[1]` selects the upper byte bank and drives BHE# active-low; `bank_enable[0]` selects the lower bank. The caller supplies lane selection. `m_io=1` means memory, `m_io=0` means I/O. `dt_r=1` means CPU-to-bus (write), `dt_r=0` means bus-to-CPU (read). `den_n` is active low.

## Explicit limitations

This is a single physical bus-cycle primitive, not a complete BIU integration. The caller must split an odd-address 16-bit word into two physical cycles. Queue-fetch arbitration, HOLD/HLDA, INTA, LOCK#, maximum-mode status/transceiver control and segment-status encoding are not implemented. This is RTL cycle sequencing, not package-pin electrical timing or silicon signoff.

## Verification

`tb_biu_bus_interface_8086` checks T1 address multiplexing/ALE, read/write polarity, memory/I/O selection, BHE# upper-bank selection, READY wait-state insertion/release, read-data capture and completion. Run `make test-m6-bus`.
