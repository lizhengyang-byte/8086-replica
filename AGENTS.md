# Repository Guidelines

Guidance for contributing to the Intel 8086 Replica SystemVerilog project.
See `docs/` for the canonical architecture, style, and verification details.

## Project Structure

- `rtl/` - synthesizable SystemVerilog sources, split into `eu/`, `biu/`,
  and `decode/`. Integrated tops are `rtl/cpu8086_m4.sv` and
  `rtl/cpu8086_m5.sv`.
- `tb/` - self-checking Icarus Verilog testbenches named `tb_<module>.sv`.
- `tests/` - independent Python reference model used for differential checks.
- `docs/` - architecture, milestone plans, coding style, and verification notes.
- `scripts/`, `.github/workflows/`, and `spice/` - tool checks, CI, and SPICE examples.

## Build, Test, and Development Commands

- `make test` - compiles and runs all unit, integration, and differential tests.
- `make lint` - runs Verilator `--lint-only` on the M4, M5, and pin-level tops.
- `make clean` - removes the generated `build/` directory.
- Individual targets such as `make test-alu8` run a single testbench.

Prerequisites: Icarus Verilog (`iverilog`/`vvp`), Python 3, and Verilator.
See `docs/TOOLCHAIN.md` for the full simulation-to-silicon toolchain.

## Coding Style & Naming Conventions

- Use SystemVerilog (`.sv`) and `logic` for all signals.
- Use `always_ff` for sequential logic and `always_comb` for combinational logic.
- Name the active-low asynchronous reset `reset_n`; avoid inferred latches.
- Make arithmetic and constant widths explicit, and document cycle semantics per module.
- Name modules in `snake_case`, testbenches with a `tb_` prefix.

## Testing Guidelines

Testbenches must be self-checking and fail with `$fatal` on mismatch.
Keep the documented M4 and bounded M5 subsets green; add regression coverage
for new instructions, flags, addressing, and stack/bus behavior. Run the full
suite with `make test` before opening a pull request.

## Commit & Pull Request Guidelines

- Write short, imperative commit summaries scoped to the change, such as
  `Implement M5 PUSH and POP general registers`.
- Reference the relevant milestone or plan in `docs/` when behavior changes.
- Pull requests must pass `make test` and `make lint`, which GitHub Actions
  also runs on every push and pull request.
- Document new instruction subsets in the matching `docs/M*.md` plan.
