# M7 BIU/EU Architecture and Implementation Specification

## 1. Objective

M7 separates the current instruction-execution flow from the bus interface
responsibilities. The goal is not merely to increase bus width. It is to model
the defining 8086 organization: an Execution Unit (EU) consumes instruction
bytes from a six-byte queue while the Bus Interface Unit (BIU) independently
prefetches code, services data and I/O requests, and arbitrates ownership of
the external bus.

M7 is downstream of the current M6 functional pin bridge. It must preserve the
M5 architectural regression and the M6 pin-level regression as compatibility
gates.

## 2. Target block decomposition

The target hierarchy is:

```text
cpu8086_m7
├── eu8086
│   ├── instruction_decoder
│   ├── execution_controller
│   ├── register_file
│   ├── alu8 / alu16 / shift_rotate
│   └── interrupt_and_flag_control
├── biu8086
│   ├── segmented_address_generator
│   ├── prefetch_queue_6
│   ├── prefetch_scheduler
│   ├── data_request_adapter
│   ├── bus_arbiter
│   └── pin_bus_8086
└── external_minimum_mode_bus
```

The EU must not directly own physical memory pins. It presents logical
requests to the BIU and consumes queue bytes through a ready/valid-style
interface. The BIU is the only block that owns address/data/control pins.

## 3. Request interfaces

### 3.1 EU-to-BIU data request

The data request channel carries:

| Field | Width | Meaning |
|---|---:|---|
| data_valid | 1 | Request is present |
| data_ready | 1 | BIU accepted/completed according to transaction contract |
| data_write | 1 | Read or write |
| data_io | 1 | Memory or I/O |
| data_address | 20 | Physical address |
| data_width | 1 | Byte or word |
| data_segment | 2 | ES/SS/CS/DS source tag |
| data_wdata | 16 | Write payload |
| data_rdata | 16 | Read payload |
| data_id | implementation-defined | Optional transaction identity |

A request remains stable until accepted. Completion is reported exactly once.
A word request is a single logical operation even if an odd address requires
two physical bus cycles.

### 3.2 EU instruction-byte consumer

The EU consumes one byte at a time:

- queue_valid: at least one byte is available;
- queue_data: oldest byte;
- queue_ip: logical IP associated with that byte;
- queue_pop: consume exactly one byte.

The EU may stall instruction decode when queue_valid is false. It must not
advance architectural IP merely because a byte was prefetched.

### 3.3 BIU prefetch producer

The BIU owns fetch_ip and the six-byte FIFO. It appends bytes only after a
completed bus read and only when the fetch epoch still matches the active
queue epoch.

## 4. Six-byte queue model

Let queue capacity be Q=6, occupancy at cycle k be q[k], consumed bytes be
c[k] in {0,1}, and fetched bytes be f[k] in {0,1,2}. Then:

[
q[k+1] = q[k] - c[k] + f[k]
]

subject to:

[
0 le q[k] le 6,qquad f[k] le 6-q[k]+c[k]
]

An EU byte request stalls when q[k]=0. A BIU prefetch is eligible only if the
queue has sufficient free space for the selected physical transfer.

The FIFO must support simultaneous push and pop without changing occupancy
when f[k]=c[k]=1. A branch, far transfer, interrupt entry or other architected
control-flow redirection flushes the queue and increments a fetch epoch.

Each outstanding prefetch request carries the epoch at issue time. A response
from an old epoch may complete electrically, but must not be inserted into
the new instruction stream.

## 5. Word-prefetch policy

The 8086 has a 16-bit external data bus and fetches the instruction stream as
words where alignment and queue space permit.

Let the logical fetch offset be F and physical address be:

[
PA = ((CS ll 4) + F) mod 2^{20}
]

The scheduler applies:

1. If PA is even and at least two queue slots are free, issue an aligned word
   fetch and append low byte then high byte.
2. If PA is odd, the first transfer selects the upper byte lane and appends
   one byte. The next fetch address is even and may use a word cycle if at
   least two slots are then free.
3. If fewer than two queue slots are available, do not overrun the FIFO.
4. A taken control transfer invalidates prefetched bytes and outstanding fetch
   responses from the prior epoch.
5. Data and I/O requests take priority over new prefetch requests. An active
   bus cycle is not preempted except by the documented bus-ownership rules.

This policy must be checked against Intel's documented BIU behavior and
instruction-queue timing before being labelled cycle-accurate.

## 6. Bus arbitration

The BIU arbitrates among:

1. An active, non-preemptible bus cycle.
2. The second physical byte cycle of an odd-address word transaction.
3. Interrupt-acknowledge sequence.
4. EU data or I/O request.
5. Instruction prefetch request.
6. Idle state.

LOCK inhibits external bus handoff for the protected instruction. HOLD may be
acknowledged only at a permitted bus boundary, never between the two physical
cycles of an odd-address word transfer and never before the complete two-cycle
INTA sequence has finished.

The exact priority between a pending data request and the second INTA cycle
is fixed by the interrupt state machine: once the interrupt-acknowledge
sequence begins, both acknowledge cycles complete before another requester
uses the bus.

## 7. Throughput and queue-stall model

For a bus clock frequency f_clk and N inserted wait states, one basic bus
cycle occupies approximately (4+N) clock periods.

An aligned word prefetch transfers two bytes:

[
R_{word} = rac{2 f_{clk}}{4+N}quad 	ext{bytes/s}
]

An isolated byte transfer moves one byte:

[
R_{byte} = rac{f_{clk}}{4+N}quad 	ext{bytes/s}
]

These are idealized bus payload rates. They exclude idle cycles, arbitration,
turnaround, odd-address penalties and data cycles. Effective instruction
throughput depends on the balance between EU byte consumption and BIU
prefetch production.

A first-order queue stability condition is:

[
E[f[k]] ge E[c[k]]
]

over a sufficiently long interval. When the BIU cannot sustain EU demand, the
EU must stall on queue underflow; it must never consume invalid data.

## 8. Required verification

### Unit level

- FIFO simultaneous push/pop at empty, one-entry, near-full and full states.
- Queue flush with an outstanding old-epoch prefetch.
- Address alignment and physical wrap at offset FFFFh.
- Word fetch lane mapping at even and odd addresses.
- Request stability and exactly-once completion.

### Integration level

- Sequential code fetch with aligned word fills.
- Entry at odd IP followed by aligned word fetches.
- Queue full while EU consumes bytes.
- EU queue underflow and resume.
- Data read/write while prefetch is pending.
- Taken short/near/far branches flush stale prefetched bytes.
- Interrupt entry flushes the correct instruction stream and returns to the
  correct logical IP.
- Odd-address word data operation prevents HOLD between its two bus cycles.
- LOCK and INTA prevent HOLD for their protected intervals.

### Differential and timing level

- Compare architectural state against an independent 8086-compatible emulator.
- Compare bus transaction traces against a reference timing table.
- Run constrained-random READY schedules and randomized instruction streams.
- Add assertions for FIFO bounds, request stability, no stale-epoch enqueue,
  no bus contention and no illegal HOLD grant.

## 9. Refactoring sequence

1. Extract the existing FIFO from cpu8086_m5 into a reusable BIU-owned module
   without changing architectural behavior.
2. Add a distinct prefetch request classification to the current memory port.
3. Add a 16-bit fetch response path and two-byte enqueue handshake.
4. Move fetch_ip and queue flush/epoch ownership into the BIU.
5. Split EU data requests from instruction fetch requests.
6. Add BIU arbitration and explicit bus ownership state.
7. Preserve a compatibility wrapper that runs the existing M5 instruction
   regression unchanged.
8. Replace byte-prefetch integration tests with word-prefetch tests while
   retaining all M4/M5 architectural and M6 pin regressions.

## 10. Implemented RTL slice (M7 bring-up)

The BIU-side building blocks are implemented in
`rtl/biu/biu_prefetch_scheduler_8086.sv`, `rtl/biu/prefetch_queue_6.sv`, and
`rtl/biu/biu_instruction_frontend_8086.sv`, and
`rtl/biu/biu_bus_arbiter_8086.sv`, `rtl/biu/biu_m7_subsystem_8086.sv`,
`rtl/biu/biu_m7_pin_adapter_8086.sv`, and
`rtl/biu/biu_m7_physical_8086.sv`. The subsystem composes the frontend and
arbiter behind a single transaction-level external bus interface; the
physical top connects that interface to the minimum-mode ALE/AD/BHE#/RD#/WR#
bus adapter. It routes
fetch responses into the EU FIFO, routes data responses to the EU data client,
and lets an accepted fetch finish before a waiting data request takes the bus.
The arbiter gives EU data/I/O requests priority over new prefetches and keeps
ownership of an accepted transaction until its response returns.
This frontend is still not wired into the M5 core or minimum-mode pin wrapper.

Current contract:

- The BIU owns a 16-bit logical `fetch_ip` and derives the 20-bit physical
  address from `CS:IP`.
- A fetch request is held as a valid/ready transaction until accepted, with
  one outstanding response tracked at a time.
- An aligned fetch requests two bytes when queue occupancy is at most four;
  an odd address or a queue with only one free slot requests one byte.
- `data_request_active` and HOLD suppress new speculative requests.
- A redirect increments `fetch_epoch`. A response issued in an older epoch
  is retired but not enqueued.
- A completed word response is emitted in little-endian order: low byte then
  high byte.
- The new six-byte FIFO accepts one or two bytes atomically, supports a
  simultaneous pop, handles ring-pointer wrap, rejects an enqueue that would
  overflow, and flushes occupancy and pointers together.
- The integrated frontend exposes an EU-facing byte stream (`eu_data`,
  `eu_empty`, `eu_pop`) independently of the BIU bus request/response ports;
  it also latches a protocol error if a response cannot be enqueued.
- The bus arbiter selects pending EU data/I/O work before speculative fetches,
  blocks new grants during HOLD, and routes the completion response to the
  requester that owned the accepted transaction.
- `biu_m7_subsystem_8086` composes these pieces into one BIU subsystem. It is
  tested with a pending data request arriving during an accepted prefetch,
  correct completion routing, resumed sequential prefetch, EU queue consumption,
  and odd-address redirect.
- `biu_m7_pin_adapter_8086` holds accepted requests stable through physical
  T1-T4 timing and returns read data during T3/Tw. It has directed tests for
  aligned word reads, odd-byte high-lane reads, and dual-lane word writes.
- `biu_m7_physical_8086` composes the transaction-level subsystem and physical
  pin adapter. Its end-to-end test uses a tri-state AD memory model to verify
  word prefetch, EU data priority, instruction-byte order, and odd-IP redirect.

Directed tests are `tb/tb_biu_prefetch_scheduler_8086.sv`,
`tb/tb_prefetch_queue_6.sv`, `tb/tb_biu_prefetch_path_8086.sv`, and
`tb/tb_biu_instruction_frontend_8086.sv`, and
`tb/tb_biu_bus_arbiter_8086.sv`, and
`tb/tb_biu_m7_subsystem_8086.sv`, `tb/tb_biu_m7_pin_adapter_8086.sv`, and
`tb/tb_biu_m7_physical_8086.sv`. They are included in the matching Make
targets, aggregate `make test`, and `make lint`.

The M7 queue consumer is now exposed on `cpu8086_m5` through the optional
`biu_external_enable`, `biu_queue_data`, `biu_queue_empty`, and
`biu_queue_pop` ports. The core exports `biu_flush`, `biu_redirect_ip`, and
`biu_redirect_cs` so an external BIU can invalidate stale prefetched bytes
and restart at the architecturally selected target in the same cycle.
The legacy internal fetch path remains the default when external mode is
disabled. A dedicated regression supplies instruction bytes from an external
queue, verifies MOV execution, takes a short branch, checks the redirect/flush,
and confirms the legacy fetch bus remains inactive.

This is the first EU/BIU integration seam, not the completed M7 migration.
The physical BIU is not yet connected to the M5 core's memory and I/O operand
request protocol. The next stage must bridge the core's level-style
`mem_req`/`mem_ready` and `io_req`/`io_ready` semantics to the BIU's
accepted-request/completion protocol, including byte/word assembly, odd
addresses, INTA sequencing, HOLD and LOCK. The existing M5 byte-fetch path
remains the compatibility default until the complete integrated system and
all legacy regressions pass.

## 11. Exit criteria

M7 is accepted only when word prefetch, six-byte queue semantics, data-priority
arbitration, branch/interrupt flushes, EU stalls, and external pin traces all
pass directed and constrained-random verification on the same commit. It is
not accepted merely because the new modules compile or the FIFO unit test
passes.


## 12. Legacy data-request bridge (incremental integration)

`rtl/biu/biu_m7_legacy_data_bridge_8086.sv` now adapts the M5 core's
level-style `mem_req/mem_ready` and `io_req/io_ready` byte phases to the
M7 BIU's accepted-request/completion interface. It captures the request owner
and metadata on the BIU acceptance handshake, suppresses re-acceptance while
the response is outstanding, and returns exactly one completion pulse to the
originating memory or I/O client. HOLD blocks a new acceptance but does not
discard a request that remains asserted by the core.

This first bridge intentionally issues one BIU byte transaction for each M5
byte phase. The M5 state machine already decomposes word operands into low and
high byte phases, so this preserves its existing architectural sequencing and
naturally covers odd-address accesses without pretending that the legacy
interface already carries a complete 16-bit payload. Aligned-word coalescing
is a later optimization and must not be added until byte-lane and completion
semantics are verified end to end.

A focused testbench covers memory write mapping, I/O read mapping, delayed
completion, duplicate suppression and HOLD deferral. The bridge is included in
the aggregate regression and Verilator lint. This does not yet constitute a
complete `cpu8086_m7` top: INTA is a separate two-cycle protocol and is not
silently translated into an ordinary I/O request. The next integration step
must add explicit INTA ownership/response handling, then connect the core,
external instruction FIFO, data bridge and physical BIU under one top-level
regression.


### External-BIU redirect target regression

A follow-up review found that the external queue mode freezes the legacy
internal `fetch_ip`. Using that pointer as the default redirect address is
therefore incorrect for control-flow events whose target is already held in
the EU architectural state. The redirect metadata now defaults to the EU
`ip`, retains the current `cs` for same-segment transfers, and explicitly
uses the popped segment for POP CS. Far RET now redirects to the saved
`far_offset` and the just-read stack segment; it must not use the segment
word as the instruction offset.

The external queue integration test now exercises POP CS and RETF in addition
to a short relative branch. These tests check both the architectural registers
and the byte-stream pointer after the queue flush. This specifically guards
against the stale internal-prefetch-pointer bug.


## 13. Integrated M7 CPU/pin top

`rtl/cpu8086_m7_pin.sv` now composes the M5 EU with the external BIU
instruction queue, the legacy byte-phase data bridge, and
`biu_m7_physical_8086`. The integrated top routes EU instruction pops and
control-flow flush metadata directly to the BIU, and routes memory/I/O byte
phases through the BIU transaction interface to the multiplexed minimum-mode
pins.

LOCK is now carried into the BIU arbiter. While LOCK is asserted, speculative
instruction fetch grants are suppressed, but EU data requests remain eligible;
this avoids deadlocking a locked read/modify/write sequence. HOLD suppresses
speculative fetch grants, but does not block a pending EU data cycle: the core
must complete its current byte/word operation before it can assert HLDA. HOLD
is masked from the BIU while LOCK or INTA owns the bus. The INTA sequencer is overlaid on
the physical pin outputs and keeps the AD bus released for the external
interrupt controller to supply the vector during the second acknowledge cycle.
The prefetch engine is disabled from the start of the core's INTA request until
the complete physical acknowledge sequence has retired.

A new end-to-end testbench, `tb/tb_cpu8086_m7_pin.sv`, runs a program using
instruction prefetch, a memory word store and a memory word readback through
the external multiplexed bus model. It injects HOLD during the first byte of
the word store and verifies that the second byte completes before HLDA is
asserted, then releases HOLD and checks architectural state, memory contents
and protocol-error status. A second program performs an OUT/IN round trip
through an emulated I/O port on the multiplexed bus; a third verifies odd-address
word write/readback across the high and low byte lanes. The physical READY input follows a deterministic
pseudo-random sequence to exercise T3/Tw wait-state backpressure. This is a simulation-level integration
gate; INTA, LOCK and HOLD still require dedicated end-to-end scenarios and
randomized wait-state schedules before M7 can be considered complete.


### End-to-end INTA and IRET path

`tb/tb_cpu8086_m7_inta.sv` supplies an interrupt type on AD[7:0] during the
second physical INTA# cycle, checks that exactly two acknowledge pulses occur,
and runs the interrupt-vector-table reads, stack pushes, handler IRET and
resumption of the interrupted instruction stream through the integrated M7
physical bus. This supplements the sequencer unit test with a full CPU/BIU/pin
path. It does not yet replace phase-by-phase waveform checks or randomized
READY testing.


### HOLD boundary correction

The arbiter's HOLD policy was tightened after reviewing the core's byte-phase
word protocol. HOLD must not prevent the EU's pending memory or I/O transaction
from being accepted; otherwise the core can wait for `mem_ready/io_ready`
while the BIU refuses the request, and can never reach the boundary at which
HLDA is legal. The arbiter now allows EU data grants during HOLD while
suppressing speculative fetch grants. The core's existing `hold_pending`
logic controls when requests stop and when HLDA can be asserted. The arbiter
regression verifies that a pending data transaction completes under HOLD,
then no new prefetch is granted.
