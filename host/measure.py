#!/usr/bin/env python3
"""Phase 4: the numbers. Same network, same test images, board and laptop.

    python3 host/measure.py                 # board and CPU
    python3 host/measure.py --cpu-only      # no board needed
    python3 host/measure.py --watts 0.5     # adds energy, from a USB meter reading of the board
"""
import argparse
import statistics
import time

import numpy as np

import board
import mnist
from quantise import infer, load_quantised, pixels

CLOCK = 27e6


def cpu(q, img):
    """The same quantised network on the CPU, written to be FAST, so the comparison is fair.

    numpy's integer matmul is slow, its float32 one uses the vendor's tuned library. Every
    number here is a whole number below 2^24, which float32 holds exactly, so the answers
    are the same bit for bit (checked below).
    """
    w1, b1, w2, b2 = (q[k].astype(np.float32) for k in ("W1", "b1", "W2", "b2"))
    scale = np.float32(1.0 / (1 << q["shift"]))

    def run(x):
        a = np.clip(np.floor((x @ w1 + b1) * scale), 0, 127)
        return a @ w2 + b2

    x = pixels(img, q).astype(np.float32)
    assert (run(x) == infer(q, img)).all(), "CPU version does not match the model"
    out = {}
    for name, batch in (("one image at a time", 1), ("batches of 1000", 1000)):
        n = 2000 if batch == 1 else len(x)
        times = []
        for rep in range(25):
            t = time.perf_counter()
            for s in range(0, n, batch):
                run(x[s:s + batch]).argmax(1)
            if rep >= 5:                               # the first runs only warm the cache
                times.append((time.perf_counter() - t) / n)
        out[name] = 1 / statistics.median(times)       # median, not best
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--cpu-only", action="store_true")
    ap.add_argument("--watts", type=float, help="board power from a USB meter while it computes")
    a = ap.parse_args()
    img, _ = mnist.load("t10k")
    q = load_quantised()
    rows = []

    if not a.cpu_only:
        b = board.Board()
        b.load_weights()
        times = []
        for k in range(50):
            t = time.perf_counter()
            b.classify(img[k])
            times.append(time.perf_counter() - t)
        clocks = b.run_resident(1000) / 1000
        rows += [("board, compute only", CLOCK / clocks, f"{clocks:.0f} clocks at 27 MHz, counted on the board"),
                 ("board, end to end", 1 / statistics.median(times), "limited by the serial cable")]
    rows += [(f"CPU, {k}", v, "numpy float32 BLAS, same integers") for k, v in cpu(q, img).items()]

    print(f"\n{'':28s}{'images/s':>12s}   how")
    for name, rate, how in rows:
        print(f"{name:28s}{rate:12,.0f}   {how}")
    if a.watts and not a.cpu_only:
        print(f"\nboard energy: {a.watts / rows[0][1] * 1e3:.2f} mJ per image "
              f"(whole board at {a.watts} W, including USB chip and LEDs)")


if __name__ == "__main__":
    main()
