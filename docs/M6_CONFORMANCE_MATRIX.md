# M6 Intel 8086 Conformance Matrix

## Reference documents

- [Intel 8086/8086-2/8086-1 datasheet, Order No. 231455-005](https://www.lo-tech.co.uk/downloads/manuals/intel/8086-datasheet.pdf)
- [Intel 8086 Family User's Manual (October 1979)](https://www.inf.pucrs.br/~calazans/undergrad/orgcomp_EC/mat_microproc/intel-8086_family_Users_Manual.pdf)

The datasheet is the primary source for package pins, minimum-mode bus controls,
signal polarity, timing windows and electrical timing parameters. This matrix
separates functional cycle sequencing from phase-level timing. A cycle-state
RTL model is not considered pin-timing signoff.

## Signal and transaction matrix

| Requirement | Intel 8086 behavior | Current implementation | Status / remaining work |
|---|---|---|---|
| Address/data bus | 20-bit address, multiplexed AD[15:0] | 20-bit request address, AD[15:0] mux | Functional path implemented |
| T1 | Address and BHE/A0 selection; ALE pulse | T1 drives address and ALE | Cycle-state behavior tested |
| T2 read | Address bus floats before RD# asserts | AD released; RD# active in T2 | Functional behavior tested; phase delays abstracted |
| T2 write | Write data and WR# begin in T2 | AD write data and WR# active in T2 | Functional behavior tested |
| T3/Tw | READY determines completion; Tw inserted after T3 | T3 then zero or more Tw states | Tested |
| T4 | RD#/WR# inactive; write data remains valid through mid-T4 | RD#/WR# inactive; AD write data held in T4 | Coarse cycle model |
| DEN# | Read/INTA: mid-T2 to mid-T4; write: start-T2 to mid-T4 | Active T2/T3/Tw; deasserted on T4 entry | Mid-cycle edges still unmodelled |
| M/IO and DT/R | Valid from preceding T4 through final T4 | Driven during T1-T4 | Preceding-T4 setup interval remains unmodelled |
| Byte lanes | BHE# and A0 select low, high or both banks | Even, odd and aligned word lanes implemented | Directed tests |
| S3/S4 | Identify alternate/ES, SS, CS/none, DS | Segment-source tags mapped | Directed integration tests |
| S5/S6/S7 | S5 reflects IF; S6 low; S7 status high after T1 | S5 from IF; S6 low; S7 high in T2-T4 | Directed tests |
| INTA | Two acknowledge cycles; INTA# active T2/T3/Tw; vector on D7-D0 in second | Two T1-T4 cycles; INTA# now deasserts in T4; vector sampled on AD[7:0] | Directed test; phase-level timing remains |
| First INTA BHE | BHE# low in first INTA T1 | BHE# low only in first INTA T1 | Integration test |
| HOLD/HLDA | Bus released at permitted T4/Ti boundary; no grant between odd-word byte cycles | Waits for bridge idle; odd-word byte pair is protected | Functional regression; midpoint/async timing remains |
| LOCK | LOCK pin exists in maximum mode; minimum-mode pin 29 is WR# | Internal lock inhibits HOLD; lock_n is a test sideband | Package pin mux not implemented |
| Prefetch | Six-byte queue; BIU attempts word fetch when at least two slots free; overlaps EU | Six-byte FIFO; byte fetches; no bus overlap with EU data cycles | Major M7 architecture work |
| HOLD during INTA | Not granted until full two-cycle acknowledge sequence completes | Core inhibits HOLD while INTA active | Directed integration test |
| WAIT/TEST | WAIT suspends; TEST must be active for at least five clocks | WAIT/TEST logic implemented | Directed test; electrical synchronization abstracted |

## M6 exit criteria

M6 is not accepted as cycle-accurate until all of the following pass:

1. Every minimum-mode signal is checked against a cycle-by-cycle timing table
   derived from the Intel datasheet.
2. ALE, AD, BHE#, RD#, WR#, DEN#, DT/R, M/IO, INTA#, HOLD and HLDA have
   explicit T-state and half-cycle contracts.
3. Read, write, I/O, INTA, aligned word, odd-address word and wait-state
   waveforms pass self-checking testbenches.
4. HOLD is tested at every bus phase, including odd-word transfers, INTA and
   locked instructions.
5. The testbench detects bus contention and verifies high-impedance ownership
   transitions.
6. The integrated CPU boots and runs programs exclusively through the external
   pin bus; no hidden abstract memory bypass is used.
7. Verilator lint and all directed/differential tests pass on the same commit.

## Work deliberately assigned to later milestones

- M7: true BIU/EU overlap, word prefetch cycles, queue-status behavior, bus
  arbitration, complete interrupt/HOLD sequencing and instruction timing.
- M8: remaining ISA/architectural corner cases, independent emulator
  differential testing, randomized constrained verification and formal
  properties.
- M9: FPGA synthesis and timing closure, then ASIC synthesis, constraints,
  PPA and physical-design feasibility. No tapeout claim is made before DRC,
  LVS, STA and signoff evidence exist.
