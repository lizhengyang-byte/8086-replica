# Architecture plan

## Compatibility target

The target is the original 8086 programmer-visible architecture and externally observable behavior, implemented independently. Microarchitectural similarity is a separate objective and will be added only where evidence supports it.

## Major blocks

- EU: instruction decode, register operations, ALU, flags, effective-address support, execution sequencing.
- BIU: segmented address generation, instruction prefetch queue, memory/I/O bus cycles.
- Memory interface: 20-bit physical address, 16-bit data bus, byte enables through A0 and BHE# behavior.
- Control: reset, interrupts, HOLD/HLDA, READY wait states, minimum/maximum mode.

## Important details to verify

- Six-byte instruction prefetch queue.
- Physical address is (segment << 4) + offset, modulo 1 MiB.
- Word accesses can begin at odd addresses and may require two bus transfers.
- Queue invalidation/refill after control transfers.
- Default segment selection and segment override behavior.
- FLAGS update and preservation rules are instruction-specific.

## Implementation strategy

1. Validate isolated blocks.
2. Implement a documented architectural subset.
3. Add decoder and execution sequencer.
4. Integrate BIU and memory transaction model.
5. Expand instruction coverage and bus behavior.
6. Only then freeze RTL for ASIC implementation.
