#!/usr/bin/env python3
"""Where each keyframe's sea is deep all over, in one small file (3.52): web/fields/*_e.avif -> web/deepsea.bin.

While time runs, close ground over deep floor is made one level coarser (app.js,
THE DEEP SEA IN PASSING), and what that may not touch is a small island. So a
cell counts as deep only when the HIGHEST point of the height map in it lies
under 1,200 m; means over a cell lost Reunion and Mauritius. One bit a cell,
256 x 128 cells, the south row first, the lowest bit the westernmost, the
keyframes in the timeline's order, each against the one before (XOR), the whole
in one deflate stream. Run after any change of the _e maps.

  python3 build/build_deepsea.py [folder with web/fields]
"""
import json, os, sys, zlib
import numpy as np
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__)); WEB = os.path.join(HERE, "..", "web")
SRC = sys.argv[1] if len(sys.argv) > 1 else WEB
W, H, DEEP = 256, 128, -1200.0


def deep(name):
    a = np.asarray(Image.open(os.path.join(SRC, "fields", name)).convert("RGB"), np.float32)[..., 0]
    a = a / 255 * 2 - 1; z = np.sign(a) * a * a * 8000
    h, w = z.shape; assert h % H == 0 and w % W == 0, (name, z.shape)
    return z.reshape(H, h // H, W, w // W).max((1, 3))[::-1] < DEEP


tl = json.load(open(os.path.join(WEB, "timeline.json")))
with ThreadPoolExecutor(8) as P: m = np.stack(list(P.map(deep, [r["e"] for r in tl])))
b = np.packbits(m, axis=2, bitorder="little"); b[1:] ^= b[:-1].copy()
z = zlib.compress(b.tobytes(), 9); open(os.path.join(WEB, "deepsea.bin"), "wb").write(z)
print("deepsea.bin: %d keyframes, %.0f KB, %.0f%% of cells deep" % (len(m), len(z) / 1024, 100 * m.mean()))
