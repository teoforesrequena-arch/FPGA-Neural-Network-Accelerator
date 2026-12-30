#!/bin/bash
# Usage: tb/verilate.sh <top module> <harness.cpp> <output binary> [extra verilator options]
#
# Verilator compiles its output with make, and make cannot work in a folder whose path
# contains spaces ("FPGA Neural Network Accelerator" does). So this copies the sources to
# a temporary folder, builds there, and brings only the finished program back.
set -e
top=$1; harness=$2; out=$3; shift 3
repo=$PWD
work=$(mktemp -d /tmp/verilate.XXXXXX)
trap 'rm -rf "$work"' EXIT
cp -R src tb "$work/"

# the toolchain next to this repo has the same problem, and its start-up script insists on
# the long path: so start the real program directly, through a link without spaces
verilator=verilator
if [ -x "$repo/../oss-cad-suite/libexec/verilator_bin" ]; then
    ln -s "$repo/../oss-cad-suite" "$work/suite"
    export VERILATOR_ROOT="$work/suite/share/verilator"
    verilator="$work/suite/libexec/verilator_bin"
fi

cd "$work"
extra=""; [ -f "src/$top.v" ] && grep -q "uart_rx" "src/$top.v" && extra="src/sync2.v"
"$verilator" --cc --exe --build -O3 -Wno-fatal -Isrc -y src --top-module "$top" "$@" \
    --Mdir obj -CFLAGS -O2 -o prog "src/$top.v" $extra "../tb/$harness" > log 2>&1 || { tail -20 log; exit 1; }
cp obj/prog "$repo/$out"
