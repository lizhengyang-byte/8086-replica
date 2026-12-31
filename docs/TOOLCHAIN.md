# Toolchain

Software required to run the 8086 replica from RTL simulation through
physical-design signoff. Stages follow `docs/ROADMAP.md` (M6/M7).

## Simulation and differential checks

- Icarus Verilog (`iverilog`, `vvp`) - compiles and runs the SystemVerilog
  testbenches; the local Windows binaries live in `.conda-env/Library/bin`.
- Python 3 - independent reference model (`tests/reference_model.py`) and
  seeded randomized checks (`tests/random_differential.py`).
- GNU Make - drives `make test` and `make lint` on Linux, WSL, or CI.

## Lint and debug

- Verilator - `make lint` runs `--lint-only` on the M4 and M5 tops.
- GTKWave - optional VCD waveform viewer.

## ASIC implementation (M6/M7)

- Yosys - RTL synthesis to a gate-level netlist.
- SkyWater SKY130 PDK via open_pdks - standard cells, LEF, and tech files.
- OpenROAD - floorplanning, placement, clock-tree synthesis, and routing.
- OpenSTA - static timing analysis and signoff.
- Magic - layout editing and DRC.
- KLayout - GDS viewing and DRC.
- netgen - layout-versus-schematic (LVS) comparison.

## Optional analog checks

- ngspice - SPICE simulation for the examples under `spice/`.

## CI

GitHub Actions installs Icarus Verilog and Verilator on Ubuntu and runs
`make test` and `make lint` on every push and pull request.
