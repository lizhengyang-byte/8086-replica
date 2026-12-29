# RTL coding conventions

- SystemVerilog (.sv), logic for signals.
- always_ff for sequential logic; always_comb for combinational logic.
- Active-low asynchronous reset is named reset_n.
- No inferred latches.
- Explicit widths on arithmetic and constants.
- Every module documents cycle semantics.
- Testbenches are self-checking and fail with $fatal.
- Architectural state changes belong in the execution/control layer, not generic ALU cells.
