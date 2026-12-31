"""TODAY'S COAST FROM THE SURVEY (3.33): `_e`, and G and B of `_w`/`_wold`, at 0 Ma.

WHY. The present keyframe is the 0 Ma PaleoDEM, and its lowlands stand a few
metres off: the Bering shelf, the Sahul shelf, the shallows round Java, the
Laptev shelf and the Amazon's mouth were dry ground, 114,000 texels of them, and
their edge was the raster's own staircase. The coast of today is a known line.

WHAT. Natural Earth 1:10m land, minor islands and the 200 m isobath (public
domain), rasterised once at 16384 x 8192 into present_coast.png and
present_shelf.png (--fetch-dir DIR with the three geojson files redraws them).
  _e   a texel on the wrong side of the survey is moved just across the
       waterline: a few metres, growing slowly offshore. Nothing else moves.
  G    the signed coast distance (coast_edge.py's encoding) from the survey.
  B    the signed distance to the surveyed 200 m line (shelf_edge.py's).
South of 60 S all three stay as they were (the ground there is bedrock under
ice, and the ice field draws the coast), and so does the Caspian, which is a lake.

Run after any rebuild of phan_0000_e / _w: python3 build/present_coast.py
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

import coast_edge as CE
import shelf_edge as SE

Image.MAX_IMAGE_PIXELS = None
HERE = os.path.dirname(os.path.abspath(__file__))
F = os.path.join(HERE, "..", "web", "fields")
W, H = 16384, 8192
SRC = {"present_coast.png": ("ne_10m_land", "ne_10m_minor_islands"),
       "present_shelf.png": ("ne_10m_bathymetry_K_200",)}
SOUTH = -60.0
CASPIAN = (45.5, 55.5, 36.0, 48.0)      # lon, lon, lat, lat


def rasterise(folder):
    for out, names in SRC.items():
        im = Image.new("1", (W, H), 0)
        d = ImageDraw.Draw(im)
        for n in names:
            for q in json.load(open(os.path.join(folder, n + ".geojson")))["features"]:
                g = q["geometry"]
                for p in ([g["coordinates"]] if g["type"] == "Polygon" else g["coordinates"]):
                    for i, r in enumerate(p):
                        d.polygon([((c[0] + 180) * W / 360 - .5, (90 - c[1]) * H / 180 - .5) for c in r], fill=0 if i else 1)
        im.save(os.path.join(HERE, out), optimize=True)
        print(out, os.path.getsize(os.path.join(HERE, out)))


def signed_km(M):
    """Exact signed distance (km, + inside M) on M's grid, band by band."""
    h, w = M.shape
    dy = 180.0 / h * CE.KM_PER_DEG
    out = np.empty((h, w), np.float32)
    band, pad, p = 128, 40, 640
    q = np.concatenate([M[:, -p:], M, M[:, :p]], 1)
    for b0 in range(0, h, band):
        b1 = min(h, b0 + band)
        y0, y1 = max(0, b0 - pad), min(h, b1 + pad)
        dx = dy * max(np.cos(np.radians(90 - (b0 + b1) * 90.0 / h)), 0.03)
        m = q[y0:y1]
        a = distance_transform_edt(m, sampling=(dy, dx)) if not m.all() else np.full(m.shape, 99.0)
        b = distance_transform_edt(~m, sampling=(dy, dx)) if m.any() else np.full(m.shape, 99.0)
        s = np.where(m, a - dy / 2, -(b - dy / 2))
        out[b0:b1] = s[b0 - y0:b1 - y0, p:-p]
    return np.clip(out, -60, 60)


def load(name):
    m = np.asarray(Image.open(os.path.join(HERE, name)).convert("L")) > 0
    return m.reshape(H // 2, 2, W // 2, 2).mean((1, 3)) >= 0.5      # 5 km


def down(a, shape):
    f = a.shape[0] // shape[0]
    return a.reshape(shape[0], f, shape[1], f).mean((1, 3))


def main():
    if "--fetch-dir" in sys.argv:
        rasterise(sys.argv[sys.argv.index("--fetch-dir") + 1])
    ep = os.path.join(F, "phan_0000_e.avif")
    Z = CE.read_Z(ep)
    h, w = Z.shape
    lat = (90 - (np.arange(h) + .5) * 180 / h)[:, None]
    lon = ((np.arange(w) + .5) * 360 / w - 180)[None]
    keep = (lat < SOUTH) | ((lon > CASPIAN[0]) & (lon < CASPIAN[1]) & (lat > CASPIAN[2]) & (lat < CASPIAN[3]))
    coast = down(signed_km(load("present_coast.png")), (h, w))
    # MOVED ACROSS, with a margin the AVIF's noise cannot undo.
    lift = 3.5 + 0.35 * np.minimum(coast, 40)
    sink = -4.5 + 0.45 * np.maximum(coast, -60)
    Zn = np.where(keep, Z, np.where(coast > 0, np.maximum(Z, lift), np.minimum(Z, sink)))
    moved = (Zn != Z).mean() * 100
    wrong = ((Z >= 0) != (coast > 0))[~keep].mean()
    e = (np.sign(Zn) * np.sqrt(np.clip(np.abs(Zn) / 8000.0, 0, 1)) + 1) / 2
    if wrong > 2e-4:                       # once: a second pass would only cost another encode
        Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(ep, "AVIF", quality=92, speed=4)
    Zr = CE.read_Z(ep)
    print("_e: %.2f %% of texels moved; on the wrong side %.3f %% -> %.3f %% (outside the kept areas)" % (
        moved, 100 * wrong, 100 * ((Zr >= 0) != (coast > 0))[~keep].mean()))
    old = CE.channel(Zr, None, (h, w))
    G = np.clip(np.round(CE.CENTRE + coast * CE.SPAN / CE.RANGE_KM), 1, 250).astype(np.uint8)
    G = np.where(keep, old, G)
    shelf = -down(signed_km(load("present_shelf.png")), (h, w))
    B = np.clip(np.round(128 + shelf * 127 / SE.RANGE_KM), 1, 255).astype(np.uint8)
    B = np.where(lat < SOUTH, SE.channel(Zr, 0.5), B)
    for n in ("phan_0000_w.webp", "phan_0000_wold.webp"):
        a = np.asarray(Image.open(os.path.join(F, n))).copy()
        assert a.shape[:2] == (h, w)
        a[..., 1], a[..., 2] = G, B
        Image.fromarray(a).save(os.path.join(F, n), "WEBP", lossless=True, exact=True, method=6)
    print("G and B of phan_0000_w and _wold from the survey")


if __name__ == "__main__":
    main()
