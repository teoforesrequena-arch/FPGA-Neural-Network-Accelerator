#!/usr/bin/env python3
"""Quantise the trained network, measure what it costs, export what the board needs.

SPEC: "Phase 3 inference lab" Blocks B and C. Everything from the pixel to the
score is integer arithmetic here, and it is the reference the Verilog has to
match bit for bit.

    python3 nn/quantise.py          # sweep, then export

Writes   nn/quantised.npz    the integers, for the Python side
         nn/weights.mem      12,736 words: 4 weights each, in the order the array loads them
         nn/bias.mem         76 words, in the accumulator's format
         src/net_params.vh   the one shift the hardware needs
         tb/mnist_img.mem    4 test images   (for make sim TOP=mnist_core / mnist_top)
         tb/mnist_exp.mem    their 10 scores and predicted digit
"""
import os

import numpy as np

import mnist
from train import accuracy, forward

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
N = 4                   # the array is 4x4
ACC_BITS = 26           # width of the accumulators outside the array


def clip(v, bits):
    return np.clip(v, -(1 << (bits - 1)), (1 << (bits - 1)) - 1)


def quantise(p, fw1, fw2, fx, fa, bits=8):
    """float parameters -> integers. fw1, fw2, fx, fa: fractional bits of W1, W2, input, activation."""
    q = {"W1": clip(np.rint(p["W1"].astype(np.float64) * 2**fw1), bits).astype(np.int64),
         "W2": clip(np.rint(p["W2"].astype(np.float64) * 2**fw2), bits).astype(np.int64),
         # a bias is added to weight * input, so it needs that product's scale, not the weight's
         "b1": np.rint(p["b1"].astype(np.float64) * 2**(fw1 + fx)).astype(np.int64),
         "b2": np.rint(p["b2"].astype(np.float64) * 2**(fw2 + fa)).astype(np.int64)}
    q.update(shift=fw1 + fx - fa, fx=fx, bits=bits)
    return q


def pixels(img, q):
    """0..255 means 0..255/256. Truncated to fx bits, as wires would do it; saturated."""
    f = q["fx"]
    v = img.astype(np.int64)
    return clip(v >> (8 - f) if f <= 8 else v << (f - 8), q["bits"])


def infer(q, img):
    """Integer inference, exactly as the hardware does it. Returns the 10 raw scores per image."""
    acc = pixels(img, q) @ q["W1"] + q["b1"]
    a = np.clip(acc >> q["shift"], 0, (1 << (q["bits"] - 1)) - 1)     # shift, saturate, ReLU
    return a @ q["W2"] + q["b2"]


def qacc(q, img, lab):
    return float((infer(q, img).argmax(1) == lab).mean())


def frac_for(largest, bits=8):
    """Most fractional bits that still hold `largest` in a signed number of this width."""
    f = bits - 1
    while largest * 2**f > 2 ** (bits - 1) - 0.5:
        f -= 1
    return f


def tiles(w):
    """(inputs, outputs) -> 32-bit words. One word = one column of a 4x4 tile = 4 rows.

    Walk: output groups, then input tiles, then columns left to right, which is the
    order in which the wavefront reaches them. Row r is byte r.
    """
    ni, no = w.shape
    w = np.pad(w, ((0, -ni % N), (0, -no % N)))
    out = []
    for go in range(0, w.shape[1], N):
        for ti in range(0, w.shape[0], N):
            for c in range(N):
                out.append(sum((int(w[ti + r, go + c]) & 0xFF) << (8 * r) for r in range(N)))
    return out


def write_mem(path, words):
    with open(os.path.join(ROOT, path), "w") as f:
        f.writelines(f"{int(v) & 0xFFFFFFFF:08x}\n" for v in words)
    print(f"wrote {path} -- {len(words)} words")


def chosen(p, cal_img):
    """Per-tensor formats: weights from their own range, activations from calibration images."""
    a1, _ = forward(p, (cal_img / 256.0).astype(np.float32))
    fa = frac_for(np.percentile(a1, 99.9))       # the top 0.1% saturate, on purpose
    return quantise(p, frac_for(np.abs(p["W1"]).max()), frac_for(np.abs(p["W2"]).max()), 7, fa), fa, a1.max()


def load_params():
    with np.load(os.path.join(HERE, "weights.npz")) as z:
        return {k: z[k] for k in z.files}


def load_quantised():
    """The exported network, as integers. The same numbers as nn/weights.mem and nn/bias.mem."""
    with np.load(os.path.join(HERE, "quantised.npz")) as z:
        return {k: z[k] if z[k].ndim else int(z[k]) for k in z.files}


def main():
    p = load_params()
    img, lab = mnist.load("train")
    ti, tl = mnist.load("t10k")
    vi, vl = img[55000:], lab[55000:]
    q, fa, amax = chosen(p, img[:2000])

    print("largest |value|:", ", ".join(f"{k} {np.abs(v).max():.3f}" for k, v in p.items()),
          f", hidden activation {amax:.2f}")
    base = accuracy(p, (ti / 256.0).astype(np.float32), tl)
    print(f"\n{'format':34s} {'bits':>4s} {'held-out':>9s} {'test':>8s} {'vs float':>9s}")
    print(f"{'float32':34s} {32:4d} {accuracy(p, (vi/256.0).astype(np.float32), vl):9.2%} {base:8.2%}")
    rows = [(f"Q{i}.{f} everywhere", quantise(p, f, f, f, f, i + f)) for i, f in ((4, 4), (2, 6), (1, 7), (8, 8))]
    rows.append((f"W1 Q1.7, W2 Q2.6, act Q{8-fa}.{fa}  <- used", q))
    for name, qq in rows:
        t = qacc(qq, ti, tl)
        print(f"{name:34s} {qq['bits']:4d} {qacc(qq, vi, vl):9.2%} {t:8.2%} {100*(t-base):+8.2f}")

    # the widest value any accumulator can ever reach, for any image at all
    worst = max(int((np.abs(q[w]).sum(0) * 127 + np.abs(q[b])).max()) for w, b in (("W1", "b1"), ("W2", "b2")))
    assert worst < 1 << (ACC_BITS - 1), "accumulator could overflow"
    print(f"\nworst-case accumulator {worst} needs {worst.bit_length() + 1} bits, hardware has {ACC_BITS}")

    np.savez_compressed(os.path.join(HERE, "quantised.npz"), **q)
    write_mem("nn/weights.mem", tiles(q["W1"]) + tiles(q["W2"]))
    write_mem("nn/bias.mem", list(q["b1"]) + list(q["b2"]) + [0, 0])
    with open(os.path.join(ROOT, "src/net_params.vh"), "w") as f:
        f.write("// written by nn/quantise.py -- do not edit\n"
                f"localparam integer SHIFT = {q['shift']};   // accumulator -> 8-bit activation\n")

    s = infer(q, ti[:4])
    write_mem("tb/mnist_img.mem", ti[:4].reshape(-1, 4).astype(np.uint32) @ (1 << (8 * np.arange(4))))
    write_mem("tb/mnist_exp.mem", np.concatenate([np.append(r, r.argmax()) for r in s]))


if __name__ == "__main__":
    main()
