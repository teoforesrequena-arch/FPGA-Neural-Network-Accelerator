#!/usr/bin/env python3
"""Generate test vectors for tb_add8.v from a Python reference model.

One line per vector, binary, no separators:

    aaaaaaaa bbbbbbbb sssssssss   ->  25 bits concatenated

$readmemb reads one token per memory word, so the three fields are packed
into a single 25-bit word and unpacked in the testbench.

In Phase 2 the `reference()` function becomes the fixed-point MAC model, and
the thing that matters is that its rounding matches the hardware's exactly.
Get that wrong and every comparison is meaningless.
"""

import random

NVEC = 32
random.seed(20260819)          # deterministic: same file every run


def reference(a: int, b: int) -> int:
    """The golden model. In Phase 2 this is where fixed-point rounding lives."""
    return a + b


def main() -> None:
    lines = []
    # A few edges first, then random fill.
    cases = [(0, 0), (255, 255), (255, 1), (1, 255), (128, 128), (0, 255)]
    while len(cases) < NVEC:
        cases.append((random.randrange(256), random.randrange(256)))

    for a, b in cases[:NVEC]:
        s = reference(a, b)
        lines.append(f"{a:08b}{b:08b}{s:09b}")

    with open("tb/add8_vectors.txt", "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print(f"wrote tb/add8_vectors.txt -- {NVEC} vectors")


if __name__ == "__main__":
    main()
