#!/usr/bin/env python3
"""Integer reference model of the array, and the vector files its testbench reads.

SPEC: "Phase 2 array lab" Block B; walkthrough in "Fixed-point reference model
line by line". No floats anywhere in the datapath: every step here has a
counterpart in the Verilog.

    python3 tb/fixed_point_model.py      # rewrites tb/array_n{2,4,8}.mem
"""
import numpy as np

W_BITS = 8
ACC_BITS = 2 * W_BITS + 4
QMIN, QMAX = -(1 << (W_BITS - 1)), (1 << (W_BITS - 1)) - 1


def quantise(a, frac):
    """float -> integer with `frac` fractional bits: round to nearest, saturate."""
    return np.clip(np.rint(np.asarray(a, np.float64) * (1 << frac)), QMIN, QMAX).astype(np.int64)


def matvec(w, x, acc_bits=ACC_BITS):
    """y[j] = sum_i w[i][j] * x[i], full precision. Raises where the hardware would wrap."""
    y = np.asarray(w, np.int64).T @ np.asarray(x, np.int64)
    if np.any(y >= 1 << (acc_bits - 1)) or np.any(y < -(1 << (acc_bits - 1))):
        raise OverflowError(f"accumulator needs more than {acc_bits} bits")
    return y


TILES = 8


def vectors(n, nvec, rng):
    w = rng.integers(QMIN, QMAX + 1, size=(n, n))
    w[:, 0] = QMIN                                   # column 0 all -128: with x = -128 below,
    xs = rng.integers(QMIN, QMAX + 1, size=(nvec, n))  # the largest sum the array can ever make
    xs[0] = QMIN
    xs[1] = 0
    xs[2] = QMAX
    return w, xs, np.array([matvec(w, x) for x in xs])


def self_check(rng):
    """The integer model must agree with a plain float matmul, to rounding error."""
    f, n = 4, 4
    w, x = rng.uniform(-1, 1, (n, n)), rng.uniform(-1, 1, n)
    y = matvec(quantise(w, f), quantise(x, f)) / (1 << 2 * f)
    err = np.abs(y - w.T @ x).max()
    # each factor is off by at most half a step: n * (0.5 + 0.5 + tiny) steps in total
    assert err < n * 1.1 / (1 << f), f"model disagrees with float: {err}"
    print(f"model vs float: max error {err:.4f} (one Q4.4 step is {1/(1<<f):.4f})")


if __name__ == "__main__":
    rng = np.random.default_rng(0)                   # fixed seed: a diff means a real change
    self_check(rng)
    for n in (2, 4, 8):
        with open(f"tb/array_n{n}.mem", "w") as f:   # per tile: w row by row, then n x's, then n y's
            for v in np.concatenate([a.ravel() for _ in range(TILES) for a in vectors(n, max(n, 3), rng)]):
                f.write(f"{int(v) & ((1 << ACC_BITS) - 1):05x}\n")
        print(f"wrote tb/array_n{n}.mem -- {TILES} tiles")
