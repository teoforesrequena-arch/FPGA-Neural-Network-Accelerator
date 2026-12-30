"""Talk to the board over USB serial. Needs: pip3 install pyserial numpy"""
import glob
import os
import struct
import sys
import time

import numpy as np
import serial

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
sys.path.insert(0, os.path.join(ROOT, "nn"))


def ports(wait=5):
    """BOARD_PORT if set, otherwise every USB serial port. The board shows up as two;
    the serial one is normally the last. After loading a design they can vanish for a
    moment, so keep looking for up to `wait` seconds."""
    if os.environ.get("BOARD_PORT"):
        return [os.environ["BOARD_PORT"]]
    end = time.time() + wait
    while True:
        found = sorted(glob.glob("/dev/cu.usbserial*") + glob.glob("/dev/ttyUSB*"), reverse=True)
        if found or time.time() > end:
            time.sleep(1 if found else 0)
            return found
        time.sleep(0.5)


def open_port(path):
    return serial.Serial(path, int(os.environ.get("BAUD", 115200)), timeout=2)


def read_mem(name):
    with open(os.path.join(ROOT, name)) as f:
        return np.array([int(line, 16) for line in f], dtype="<u4")


class Board:
    """The commands of src/mnist_top.v."""

    def __init__(self):
        found = ports()
        for path in found:
            try:
                self.s = open_port(path)
            except (serial.SerialException, OSError) as e:
                print(f"{path}: {e}")
                continue
            self.s.reset_input_buffer()
            self.s.write(b"\x05")
            if self.s.read(1) == b"K":
                print(f"board found on {path}")
                return
            self.s.close()
        sys.exit("No answer from the board. Ports tried: " + (", ".join(found) or "none, is it plugged in?") +
                 "\nIs mnist_top flashed (make flash TOP=mnist_top)? Is `screen` still open on the port?")

    def _read(self, n):
        data = self.s.read(n)
        if len(data) != n:
            sys.exit(f"the board sent {len(data)} of {n} bytes, then stopped. Press S1 (reset) and retry.")
        return data

    def load_weights(self):
        words = np.concatenate([read_mem("nn/weights.mem"), read_mem("nn/bias.mem")])
        self.s.write(b"\x03" + words.tobytes())
        self.s.flush()
        got, = struct.unpack("<I", self._read(4))
        want = int(words.astype(np.uint64).sum() & 0xFFFFFFFF)
        if got != want:
            sys.exit(f"weights arrived damaged: checksum {got:08x}, expected {want:08x}. Run it again.")
        print(f"weights loaded, checksum {got:08x} correct")

    def classify(self, image):
        self.s.write(b"\x02" + image.tobytes())
        return self._read(1)[0]

    def scores(self):
        self.s.write(b"\x04")
        return np.frombuffer(self._read(40), "<i4")

    def run_resident(self, n):
        """Run the image already on the board n times. Returns total clocks, counted on the board."""
        self.s.timeout = 2 + n / 100
        self.s.write(b"\x01" + struct.pack("<H", n))
        clocks, = struct.unpack("<I", self._read(4))
        self.s.timeout = 2
        return clocks
