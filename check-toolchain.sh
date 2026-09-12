#!/usr/bin/env bash
# check-toolchain.sh -- does the desk actually have what the lab needs?
# Run this at the end of the install block. Every line should say OK.

echo "Tang Nano 9K toolchain check"
echo "----------------------------"

ok=0
fail=0

need() {
  local bin="$1" why="$2"
  if command -v "$bin" >/dev/null 2>&1; then
    printf "  OK    %-18s %s\n" "$bin" "$(command -v "$bin")"
    ok=$((ok+1))
  else
    printf "  MISS  %-18s %s\n" "$bin" "$why"
    fail=$((fail+1))
  fi
}

need yosys              "synthesis -- from oss-cad-suite"
need nextpnr-himbaechel "place and route -- from oss-cad-suite"
need gowin_pack         "bitstream packing (apicula) -- from oss-cad-suite"
need openFPGALoader     "flashing -- from oss-cad-suite"
need iverilog           "simulation -- from oss-cad-suite"
need vvp                "simulation runtime -- from oss-cad-suite"
need verilator          "fast simulation (optional for now)"
need python3            "test vector generation"

echo
if command -v surfer >/dev/null 2>&1; then
  echo "  OK    surfer             $(command -v surfer)"
elif command -v gtkwave >/dev/null 2>&1; then
  echo "  OK    gtkwave            $(command -v gtkwave)"
else
  echo "  MISS  waveform viewer    brew install surfer"
  fail=$((fail+1))
fi

echo
echo "Board:"
if command -v openFPGALoader >/dev/null 2>&1; then
  # -b tangnano9k matters: without it openFPGALoader falls back to a generic
  # FT2232 cable and fails before it looks for this board at all.
  openFPGALoader --detect -b tangnano9k 2>&1 | sed 's/^/  /' || true
  echo
  echo "  Expect: idcode 0x100481b, GW1NR-9C."
  echo "  If it says 'device not found':"
  echo "    1. is the board plugged in"
  echo "    2. ls /dev/cu.usbserial-*   <- if that lists nothing, the USB-C cable"
  echo "       is charge-only. A data cable makes the BL702 serial port appear."
else
  echo "  openFPGALoader missing -- cannot check"
fi

echo
echo "$ok present, $fail missing"
