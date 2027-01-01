"""The green delta of the Nile in today's world sheets (3.46).

The close tiles draw it from 3.46 on (index__FRAG); the sheets were baked before.
Without this the delta turns green when the tiles land. Not needed after the next
bake of the sheets. Run once: python3 build/paint_delta.py
"""
import os
import numpy as np
from PIL import Image

WEB = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "web")
CAIRO = (31.18, 30.02)
GREEN = np.array([78.0, 94.0, 52.0])      # what the tiles show there, in the sheets' own tone


def wedge(w, h):
    lon = (np.arange(w) + 0.5) / w * 360 - 180 - CAIRO[0]
    lat = 90 - (np.arange(h) + 0.5) / h * 180 - CAIRO[1]
    x, y = np.meshgrid(lon, lat)
    inside = np.minimum(x + 0.03 + 0.70 * y, 0.03 + 0.66 * y - x)
    s = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1))
    return 0.9 * s(-0.02, 0.08, inside) * s(0.02, 0.10, y) * ((y > -0.1) & (y < 1.8))


def paint(name, **save):
    p = os.path.join(WEB, name)
    a = np.array(Image.open(p).convert("RGBA")).astype(np.float32)
    dry = np.clip((a[..., 0] - a[..., 2] + 12) / 24, 0, 1)      # the sea is bluer than it is red; the land flag in alpha is too coarse for this shore
    k = (wedge(a.shape[1], a.shape[0]) * dry)[..., None]
    tone = GREEN * (0.85 + 0.15 * a[..., :3].mean(-1, keepdims=True) / 140.0)
    a[..., :3] = a[..., :3] * (1 - k) + tone * k
    Image.fromarray(a.round().clip(0, 255).astype(np.uint8), "RGBA").save(p, **save)


if __name__ == "__main__":
    paint("sheets/phan_0000_s.avif", quality=88, speed=4)
    paint("sheets2048/phan_0000_s.avif", quality=88, speed=4)
    paint("sheets1024/phan_0000_s.webp", quality=84, exact=True, method=6)
