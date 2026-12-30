"""Mark the dry ground below sea level as dry, at the present day (3.28).

    python3 dry_basins.py            # rewrites phan_0000_w.webp and phan_0000_wold.webp

The shader draws water wherever the ground is below the water surface. That is
right for a sea and wrong for a basin the sea cannot reach: the Qattara
Depression (-133 m) and the floor of the Danakil (-125 m) drew as two blue
lakes in the desert. The lake field's green channel already carries a "dry"
code for the drained Mediterranean at 5 Ma; the same code marks these, and
app.js sends uDry 2 or 3 when the present keyframe is one of the pair, which
lowers the water surface there and leaves the salt of a drained sea out.

Run after coast_edge.py, which rewrites that channel.
"""
import os

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

F = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "web", "fields")
# name: west, east, south, north. The Dead Sea trough holds a real lake and is left alone.
BASINS = {"Qattara": (25.0, 30.0, 27.8, 30.7), "Danakil": (39.4, 41.9, 11.3, 14.9),
          "Turfan": (88.0, 91.0, 42.0, 43.3), "Chott el Djerid and Melrhir": (5.5, 9.4, 33.2, 34.8),
          "Lake Eyre": (136.0, 138.9, -30.0, -27.0), "Death Valley": (-117.4, -116.3, 35.6, 36.8)}


def main():
    e = np.asarray(Image.open(os.path.join(F, "phan_0000_e.avif")).convert("L"), float) / 255.0
    s = 2 * e - 1
    z = np.sign(s) * s * s * 8000.0
    H, W = z.shape
    lab, n = ndi.label(z < 0, np.ones((3, 3)))
    size = np.bincount(lab.ravel())
    mask = np.zeros((H, W), bool)
    for name, (w, ea, so, no) in BASINS.items():
        y0, y1 = int((90 - no) / 180 * H), int((90 - so) / 180 * H)
        x0, x1 = int((w + 180) / 360 * W), int((ea + 180) / 360 * W)
        box = np.zeros_like(mask)
        box[y0:y1, x0:x1] = True
        m = box & (z < 0) & (size[lab] < 2000)      # the open sea is one huge patch
        print("%-28s %4d cells below sea level, dry" % (name, m.sum()))
        mask |= m
    mask = ndi.binary_dilation(mask, iterations=2) & ((z >= 0) | mask)
    for f in ("phan_0000_w.webp", "phan_0000_wold.webp"):
        p = os.path.join(F, f)
        a = np.array(Image.open(p))
        a[..., 1][a[..., 1] == 255] = 250
        a[..., 1][mask] = 255
        Image.fromarray(a).save(p, "WEBP", lossless=True, exact=True, method=6)


if __name__ == "__main__":
    main()
