#!/usr/bin/env python3
"""The milestone: handwritten digits, classified by the circuit.

    make flash TOP=mnist_top  &&  python3 host/classify.py          # 20 images
    python3 host/classify.py 10000                                  # the whole test set, ~12 minutes

All 10 raw scores are compared with the Python model for the first 100 images, the
predicted digit for all of them. A single difference is a hardware bug, not rounding.
"""
import sys

from board import Board
import mnist
from quantise import infer, load_quantised


def draw(img):
    for row in img.reshape(28, 28)[2:26]:
        print("   " + "".join(" .:-=+*#%@"[v // 26] * 2 for v in row))


def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 20
    img, lab = mnist.load("t10k")
    n = min(n, len(img))
    want = infer(load_quantised(), img[:n])

    b = Board()
    b.load_weights()
    right = differ = 0
    for k in range(n):
        d = b.classify(img[k])
        ok = d == want[k].argmax() and (k >= 100 or (b.scores() == want[k]).all())
        differ += not ok
        right += d == lab[k]
        if k == 0:
            draw(img[0])
            print(f"\nthe board says: {d}\n")
        if not ok:
            print(f"image {k}: board {d}, model {want[k].argmax()}, true {lab[k]}  <- DIFFERS FROM THE MODEL")
        elif n <= 50:
            print(f"image {k:3d}: board {d}, true {lab[k]}{'' if d == lab[k] else '   wrong, and so is the model'}")
        elif k % 500 == 499:
            print(f"{k + 1} done, {right / (k + 1):.2%} right, {differ} differ from the model")
    print(f"\naccuracy {right}/{n} = {right / n:.2%}, {differ} images differ from the Python model")
    print("PASS: hardware matches the model" if differ == 0 else "FAIL: this is a hardware bug")
    sys.exit(bool(differ))


if __name__ == "__main__":
    main()
