#!/usr/bin/env python3
"""Write build/testset.bin: all 10,000 test images with the integer model's scores (for make testset)."""
import os

import numpy as np

import mnist
from quantise import ROOT, infer, load_quantised

img, lab = mnist.load("t10k")
s = infer(load_quantised(), img)
rec = np.zeros(len(img), dtype=[("px", "u1", 784), ("score", "<i4", 10), ("pred", "u1"), ("label", "u1"), ("pad", "u1", 2)])
rec["px"], rec["score"], rec["pred"], rec["label"] = img, s, s.argmax(1), lab
os.makedirs(os.path.join(ROOT, "build"), exist_ok=True)
rec.tofile(os.path.join(ROOT, "build", "testset.bin"))
print(f"wrote build/testset.bin -- model accuracy {(s.argmax(1) == lab).mean():.2%}")
