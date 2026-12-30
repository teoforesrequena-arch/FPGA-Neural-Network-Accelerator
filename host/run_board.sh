#!/bin/bash
# Everything that needs the physical board, in order, stopping at the first failure.
# Run it as:  make board          Output is also saved in board-results.txt
set -o pipefail
cd "$(dirname "$0")/.." || exit 1
LOG=board-results.txt
VENV=.venv

fail() { echo; echo "STOPPED at: $1"; echo "The full output is in $LOG"; exit 1; }

flash() {
    echo "--- building and loading $1 (a minute or more, the tools are quiet)"
    make bit TOP="$1" > "build/$1.log" 2>&1 || { tail -15 "build/$1.log"; fail "building $1"; }
    grep "Max frequency" "build/$1.log" | tail -1
    openFPGALoader -b tangnano9k "build/$1.fs" > build/load.log 2>&1 || {
        tail -5 build/load.log; fail "loading $1 onto the board. Is it plugged in, with a USB cable that carries data?"; }
}

main() {
    date
    mkdir -p build
    for t in yosys nextpnr-himbaechel gowin_pack openFPGALoader; do
        command -v $t > /dev/null || fail "looking for $t. It should be in ../oss-cad-suite/bin"
    done
    # apycula provides gowin_pack. The one in oss-cad-suite 2026-08-20 (0.33.dev) crashes on
    # multipliers with KeyError IRBY_IREG0BL_0, fixed in 0.34. The Makefile prefers this copy.
    if ! "$VENV/bin/python" -c "import numpy, serial, importlib.metadata as m; assert m.version('apycula') == '0.36'" 2> /dev/null; then
        echo "--- setting up Python (once)"
        { [ -x "$VENV/bin/python" ] || python3 -m venv "$VENV"; } &&
            "$VENV/bin/python" -m pip install -q --disable-pip-version-check numpy pyserial apycula==0.36 ||
            fail "installing numpy, pyserial and apycula"
    fi
    PY="$VENV/bin/python -u"

    echo; echo "=== 1 of 4: the serial link";          flash uart_loopback; $PY host/loopback_test.py || fail "the serial link"
    echo; echo "=== 2 of 4: the 4x4 array";            flash uart_array;    $PY host/array_test.py    || fail "the array"
    echo; echo "=== 3 of 4: handwritten digits";       flash mnist_top;     $PY host/classify.py 200  || fail "classifying digits"
    echo; echo "=== 4 of 4: measuring";                $PY host/measure.py || fail "measuring"
    echo; echo "ALL FOUR PASSED. The digits above were classified by the circuit."
}
main 2>&1 | tee "$LOG"
