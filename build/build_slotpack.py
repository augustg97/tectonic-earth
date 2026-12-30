#!/usr/bin/env python3
"""Every keyframe's plate slots, small, in one file (3.33): web/fields/*_p.webp -> web/slots.bin.

A fast drag of the slider passes ages whose plate raster has not come, and the
ground carried from the last close view cannot be placed without one (app.js,
THE TIMELINE IN MOTION). The file is a 4-byte length, a JSON head
{"w","h","at":{age:[start,length]}} and, from there, one deflate stream a
keyframe: w x h bytes, the south row first, a slot number each (the raster's
own code). Run after any rebuild of the _p rasters.

  python3 build/build_slotpack.py
"""
import json, os, struct, zlib
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__)); F = os.path.join(HERE, "..", "web", "fields")
W, H = 512, 256
out, at = b"", {}
for n in sorted(os.listdir(F)):
    if not n.endswith("_p.webp"): continue
    t, a = n.split("_")[:2]
    im = Image.open(os.path.join(F, n)); im = np.asarray(im.convert("RGB"))[..., 0]
    h, w = im.shape
    s = im[((np.arange(H) + .5) * h / H).astype(int)][:, ((np.arange(W) + .5) * w / W).astype(int)][::-1]
    z = zlib.compress(np.ascontiguousarray(s).tobytes(), 9)
    at[str(int(a) * (-1 if t == "fut" else 1))] = [len(out), len(z)]; out += z
head = json.dumps({"w": W, "h": H, "at": at}, separators=(",", ":")).encode()
p = os.path.join(HERE, "..", "web", "slots.bin")
open(p, "wb").write(struct.pack("<I", len(head)) + head + out)
print("slots.bin: %d keyframes, %.0f KB" % (len(at), os.path.getsize(p) / 1024))
