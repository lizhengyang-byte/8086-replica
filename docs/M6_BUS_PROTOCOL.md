# M6 Minimum-Mode Bus Interface

`rtl/cpu8086_pin.sv` combines the architectural core with the multiplexed
minimum-mode bus bridge in `rtl/biu/pin_bus_8086.sv`. The wrapper exposes
`ALE`, `BHE#/S7`, `AD[15:0]`, `A16/S3`-`A19/S6`, `M/IO#`, `DT/R#`, `DEN#`,
`RD#`, `WR#`, `READY`, `INTA#`, `HOLD`, `HLDA`, and active-low
`TEST#`. `lock_n` is an internal verification sideband, not a minimum-mode
package pin.

## Transaction semantics

The bridge transfers one byte or one aligned word per cycle:

- T1 drives the low 16 address bits on `AD`, drives upper address bits on the
  multiplexed upper pins, and asserts `ALE`.
- T2 removes the address. Reads release `AD`; writes drive the selected byte
  lane(s) and assert `WR#`. `RD#` or `WR#`, `DEN#`, `DT/R#`, and `M/IO#`
  control the transfer. RD#/WR# are active in T2/T3/Tw. The physical 8086
  deasserts DEN# midway through T4; this clock-state RTL model deasserts DEN#
  on entry to T4, while write data remains driven through T4.
- T3 samples `READY`. If it is low, `Tw` states are inserted until `READY` is
  high.
- T4 releases the active transfer controls. A changed request can start its
  T1 immediately after T4; otherwise the bridge returns to IDLE.

Even addresses use `AD[7:0]` with `BHE#` high. Odd addresses use `AD[15:8]`
with `BHE#` low. BHE# is valid during T1 and is latched by the system at ALE;
during T2-T4 the multiplexed pin carries S7, which is held high. I/O requests
use `M/IO#=0` and force address bits 19:16 low.

An aligned word access at an even address drives both lanes with `BHE#` and
`AD0` low. The wrapper buffers the low write byte until the core supplies the
high byte, then performs one word bus cycle. For aligned reads it returns the
low byte immediately, caches the high byte, and services the core's second
byte request without another bus cycle. An unaligned word at an odd address
remains two byte cycles on adjacent addresses.

## Upper address/status pins

During T1 the four multiplexed upper pins drive `A16`-`A19`. During T2-T4 of a
memory cycle, `A16/S3` and `A17/S4` identify the segment source:
ES=`00`, SS=`01`, CS=`10`, DS=`11`. `A18/S5` reflects FLAGS.IF, and `A19/S6`
remains low, matching the original 8086. I/O cycles do not use a segment
status but S5 still reflects IF.

The core tags each memory transaction with its segment source. Prefetch uses
CS, default ModR/M data accesses use DS, BP/SP-based stack forms use SS, and
string operations distinguish source and ES destination cycles. Aligned word
writes retain the first byte request's tag until the second byte is coalesced.

## Request ownership

The requester must hold a request stable through ready. If prefetch is
superseded by a data access or interrupt entry, the active bus cycle runs
through T3/T4 but never asserts ready, so stale data is not returned to the
core. The replacement request starts in T1 after that T4.
The requester can instead present a distinct next transaction during T4; the
bridge captures it and starts the next T1 without an intervening IDLE cycle.

## Bus lock

Decoding `LOCK` (`F0`) sets the core lock state for the following instruction.
The core lock state remains active for the following instruction and blocks
HOLD arbitration. The wrapper exposes this state through `lock_n` for
verification; it is not a physical minimum-mode output. `tb_cpu8086_pin`
checks that the lock state covers a locked word read-modify-write.

## Bus hold

HOLD is not acknowledged while the core's LOCK state is active, while an
interrupt-acknowledge sequence is in progress, or between the two byte bus
cycles of an odd-address word transfer. After the current bus transaction (or
both byte cycles of an odd word) completes and the bridge returns to IDLE,
`HLDA` is asserted.
While `HLDA` is high, `AD` and the bus control/address pins are released to
high impedance and the core stops issuing requests. Removing HOLD clears
`HLDA` and resumes bus transactions.

Maskable interrupts run through `rtl/biu/inta_cycle_8086.sv`. After the memory
bridge is idle, the controller executes two full T1-T4 acknowledge cycles.
Each inserts Tw states as required, asserts `ALE` in T1, and drives `INTA#`
and `DEN#` in T2/T3/Tw (both are inactive in T4). `RD#` and `WR#` stay
inactive and `AD` is released for the first cycle. `BHE#` is low in the first
INTA T1 and high in the second. During the second T3/Tw the core samples the
interrupt type from `AD[7:0]`.

`TEST#` controls the architectural WAIT instruction. While it is high, WAIT
suspends without executing the following instruction; asserting TEST# low
releases execution. The external test device must hold TEST# low for at least
five clocks. An enabled interrupt may terminate the suspended execution, with
the interrupt return address retaining WAIT so IRET re-fetches and rechecks
TEST#.

## Verification boundary

`tb_pin_bus_8086` checks read/write cycles, byte lanes, address pins, I/O
selection, tri-state turnaround, wait states, superseded requests, and
back-to-back T4-to-T1 transactions.
`tb_inta_cycle_8086` checks both acknowledge cycles, wait states, and the
separate ready pulses for the two core states.
`tb_cpu8086_pin` boots machine code through the pins, checks aligned and
unaligned word bus-cycle counts, services an INTR using a vector supplied on
`AD[7:0]`, verifies `LOCK#`, and checks HOLD/HLDA bus release and resume.
It also verifies that word reads, writes, and string moves wrapping from
logical offset `FFFFh` to `0000h` use the same segment rather than incrementing
the physical address into the next segment, and that HOLD is deferred across
both bus cycles of an odd-address word transfer.

This is not yet exact 8086 timing. The current bridge does not overlap prefetch
with execution bus cycles, reproduce every original setup/hold interval, or
provide exact phase-level `INTA#` and HOLD/HLDA timing. Pin 29 is `WR#` in
minimum mode; `LOCK` occupies that pin in maximum mode. Exact package-mode
pin multiplexing and half-clock setup/hold timing remain M6 work.
