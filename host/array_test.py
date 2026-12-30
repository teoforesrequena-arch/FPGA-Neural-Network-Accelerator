#!/usr/bin/env python3
"""Phase 2 on the board: 4x4 matrix multiplies, checked against integer numpy.

    make flash TOP=uart_array  &&  python3 host/array_test.py
"""
import sys

import numpy as np

from board import open_port, ports


def multiply(s, w, x):
    s.write(w.astype(np.int8).tobytes() + x.astype(np.int8).tobytes())
    r = s.read(12)
    if len(r) != 12:
        return None
    return np.array([int.from_bytes(r[3 * k:3 * k + 3], "little", signed=True) for k in range(4)])


def main():
    rng = np.random.default_rng(1)
    w, x = np.arange(1, 17).reshape(4, 4), np.array([1, 2, 3, 4])
    for path in ports():
        s = open_port(path)
        s.reset_input_buffer()
        y = multiply(s, w, x)
        if y is not None:
            break
        s.close()
    else:
        sys.exit("No answer. Is uart_array flashed? Press S1 (reset) and retry.")
    print(f"port {path}\nw =\n{w}\nx = {x}\nboard says y = {y}, numpy says {w.T @ x}")

    bad = int(not np.array_equal(y, w.T @ x))
    for _ in range(100):
        w, x = rng.integers(-128, 128, (4, 4)), rng.integers(-128, 128, 4)
        y = multiply(s, w, x)
        if y is None:
            sys.exit("the board stopped answering. Press S1 (reset) and retry.")
        if not np.array_equal(y, w.T @ x):
            bad += 1
            print(f"FAIL w={w.tolist()} x={x.tolist()}: board {y}, numpy {w.T @ x}")
    print(f"{'FAIL' if bad else 'PASS'}: {101 - bad} of 101 matrix multiplies correct")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
