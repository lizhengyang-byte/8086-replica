# Intel 8086 Replica

An educational, incremental reimplementation of an Intel 8086-compatible CPU using SystemVerilog and modern CMOS-oriented ASIC flows.

> **Status: early RTL scaffold (M0 + initial M1 blocks).** This is not a complete or verified 8086 implementation. It does not claim transistor-level reproduction of the original HMOS silicon.

## Current RTL

- rtl/eu/alu16.sv: 16-bit ALU primitive (ADD/ADC/SUB/SBB/logical/INC/DEC/CMP/TEST).
- rtl/eu/register_file_8086.sv: eight general registers with byte aliases and four segment registers.
- rtl/eu/flags_register.sv: FLAGS storage with reserved-bit behavior and masked writes.
- rtl/biu/segmented_address.sv: 20-bit physical address calculation.
- rtl/biu/prefetch_queue.sv: six-byte FIFO primitive.

Directed testbenches are under tb/. Run make test with Icarus Verilog installed. make lint uses Verilator.

## Important limitations

The repository is still an early scaffold. The register file and FLAGS block are not yet integrated into a CPU datapath. There is no complete instruction decoder/executor, full EU/BIU, cycle-accurate bus timing, complete 8086 compatibility suite, original microcode reconstruction, or tapeout signoff. Testbenches have been authored but must pass simulator/CI before these blocks are treated as verified.

The original 8086 used an HMOS/NMOS-family process. A SKY130 implementation would be a modern CMOS architectural reimplementation, not a physical copy of the original chip.

## Next milestone

Integrate register/FLAGS state into a controlled execution datapath, then implement ModR/M decoding and effective-address generation.
