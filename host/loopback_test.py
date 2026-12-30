#!/usr/bin/env python3
"""Phase 1 on the board: every byte value, then 2,000 random bytes, must come back.

    make flash TOP=uart_loopback  &&  python3 host/loopback_test.py

Sent in bursts of 32. The echo circuit can hold only one waiting byte, and it sends each
byte a clock or two slower than it receives one, so an endless stream would overrun it.
(mnist_top does not echo; its 51 KB weight load is the long-stream test, with a checksum.)
"""
import random
import sys

from board import open_port, ports


def main():
    for path in ports(wait=10):
        s = open_port(path)
        s.reset_input_buffer()
        s.write(b"U")
        if s.read(1) == b"U":
            break
        s.close()
    else:
        sys.exit("FAIL: nothing comes back. Is uart_loopback flashed? Is `screen` still open on the port?")
    print(f"port {path}")
    s.timeout = 5
    rng = random.Random(1)
    for name, data in (("all 256 values", bytes(range(256))), ("2,000 random bytes", rng.randbytes(2000))):
        got = b""
        for k in range(0, len(data), 32):
            s.write(data[k:k + 32])
            got += s.read(len(data[k:k + 32]))
            if got != data[:len(got)] or len(got) < min(k + 32, len(data)):
                break
        if got != data:
            bad = sum(a != b for a, b in zip(got, data))
            sys.exit(f"FAIL {name}: {len(got)} of {len(data)} bytes came back, {bad} of them wrong")
        print(f"{name}: all correct")
    print("PASS: the serial link works in both directions")


if __name__ == "__main__":
    main()
