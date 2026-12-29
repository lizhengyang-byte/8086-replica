#!/usr/bin/env sh
set -eu
for tool in iverilog vvp; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing required tool: $tool" >&2
    exit 1
  fi
done
echo "Required simulation tools found."
for tool in verilator ngspice; do
  if command -v "$tool" >/dev/null 2>&1; then echo "$tool: available"; else echo "$tool: optional, not found"; fi
done
