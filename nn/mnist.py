"""Download and read MNIST (28x28 images of handwritten digits). Cached in data/."""
import gzip
import os
import subprocess

import numpy as np

URL = "https://ossci-datasets.s3.amazonaws.com/mnist/"
DATA = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "data")


def _read(name, header):
    path = os.path.join(DATA, name)
    if not os.path.exists(path):
        os.makedirs(DATA, exist_ok=True)
        print("downloading", name)
        # curl, because Python on a Mac often has no certificates set up
        subprocess.run(["curl", "-fsSL", "-o", path + ".part", URL + name], check=True)
        os.replace(path + ".part", path)
    with gzip.open(path) as f:
        return np.frombuffer(f.read()[header:], np.uint8)


def load(split):
    """split is "train" (60,000) or "t10k" (10,000). Returns uint8 images (n, 784) and labels (n,)."""
    return (_read(f"{split}-images-idx3-ubyte.gz", 16).reshape(-1, 784),
            _read(f"{split}-labels-idx1-ubyte.gz", 8))
