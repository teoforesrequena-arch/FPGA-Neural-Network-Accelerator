#!/usr/bin/env python3
"""Train the float network: 784 -> 64 -> 10, ReLU, plain SGD. Writes nn/weights.npz.

SPEC: "Phase 3 inference lab" Block A. The last 5,000 training images are held
out: every choice (epochs, number formats) is made on those, and the 10,000
test images are only used to report the final number.

    python3 nn/train.py        # about a minute
"""
import os

import numpy as np

import mnist

HERE = os.path.dirname(os.path.abspath(__file__))
EPOCHS, BATCH, LR = 30, 64, 0.1


def forward(p, x):
    a1 = np.maximum(0.0, x @ p["W1"] + p["b1"])
    return a1, a1 @ p["W2"] + p["b2"]


def accuracy(p, x, y):
    return float((forward(p, x)[1].argmax(1) == y).mean())


def main():
    rng = np.random.default_rng(0)
    img, lab = mnist.load("train")
    x, y = (img / 256.0).astype(np.float32), lab      # /256, not /255: see quantise.py
    xt, yt, xv, yv = x[:55000], y[:55000], x[55000:], y[55000:]

    p = {"W1": rng.normal(0, np.sqrt(2 / 784), (784, 64)), "b1": np.zeros(64),
         "W2": rng.normal(0, np.sqrt(2 / 64), (64, 10)), "b2": np.zeros(10)}
    p = {k: v.astype(np.float32) for k, v in p.items()}

    for ep in range(EPOCHS):
        lr = np.float32(LR * 0.5 ** (ep // 8))
        order = rng.permutation(len(xt))
        for s in range(0, len(xt) - BATCH + 1, BATCH):
            b = order[s:s + BATCH]
            xb = xt[b]
            a1, z2 = forward(p, xb)
            e = np.exp(z2 - z2.max(1, keepdims=True))
            g2 = e / e.sum(1, keepdims=True)           # softmax, only needed for training
            g2[np.arange(BATCH), yt[b]] -= 1
            g2 /= BATCH
            g1 = (g2 @ p["W2"].T) * (a1 > 0)
            p["W2"] -= lr * (a1.T @ g2)
            p["b2"] -= lr * g2.sum(0)
            p["W1"] -= lr * (xb.T @ g1)
            p["b1"] -= lr * g1.sum(0)
        if ep % 5 == 4:
            print(f"epoch {ep + 1:2d}  held-out accuracy {accuracy(p, xv, yv):.4f}")

    ti, tl = mnist.load("t10k")
    print(f"float32 test accuracy {accuracy(p, (ti / 256.0).astype(np.float32), tl):.4f}")
    np.savez_compressed(os.path.join(HERE, "weights.npz"), **p)


if __name__ == "__main__":
    main()
