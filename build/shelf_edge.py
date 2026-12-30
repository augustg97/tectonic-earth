"""THE SHELF BREAK AS A DISTANCE (3.17): the blue channel of every `_w` field.

WHY. The ocean palette draws the continental shelf pale and the slope and abyss
dark, and the step between them -- the shelf break, where the floor falls from
~150 m to ~2,000 m over a few tens of km -- is the sharpest line in a real
ocean seen from orbit (the Bahamas against the Tongue of the Ocean, the Grand
Banks, the East China Sea). The shader could only draw it from the elevation
field's ~10 km texels, which carry +/-150 m of noise across exactly that depth
band, so a sharp threshold on the raw depth flickered into lace along every
margin; the fix was to threshold a depth smoothed over ~60 km, which traded the
lace for a soft halo ~100 km wide -- "the divide between deep sea floor and
shallower crust looks fuzzy".

WHAT. Per keyframe, the signed distance in km to the BREAK isobath of a
DENOISED bathymetry (median 3x3, then a light Gaussian), positive on the shelf
side, from exact distance transforms with the longitude spacing of each
latitude band, refined to sub-texel near the isobath by the linear estimate
(depth - BREAK) / |gradient|. A distance field interpolates smoothly, so the
shader can put a one-pixel antialiased edge on its zero at any zoom -- the
technique behind crisp text drawn from signed distance fields -- and the noise
never reaches the edge because the isobath came from the denoised field.

ENCODING. 1..255 over +/-RANGE_KM (0.31 km a level); 0 is reserved for "no
field", so a lake file baked before this reads as absent, not as open ocean.
"""
import glob
import os
import sys

import numpy as np
from scipy.ndimage import binary_dilation, distance_transform_edt, gaussian_filter, label, median_filter, minimum, zoom

BREAK = -180.0          # m: the isobath the shelf ends at
BASIN = -330.0          # m: a hollow that never gets this deep is part of its shelf
RANGE_KM = 40.0         # encoded +/- range
KM_PER_DEG = 111.2
WORK_W = 2048           # distance transforms at <= this width, then upsampled


def _hollows(Zs):
    """Deeper than BREAK but closed off on the shelf and never reaching the
    slope (3.27). A break leads down to deep water; drawing one round every
    225 m basin of an epicontinental sea laid hundreds of ruled pools on it."""
    p = Zs.shape[1] // 4
    q = np.concatenate([Zs[:, -p:], Zs, Zs[:, :p]], 1)
    lab, n = label(q <= BREAK, np.ones((3, 3)))
    low = np.asarray(minimum(q, lab, np.arange(n + 1)))
    return ((low > BASIN) & (np.arange(n + 1) > 0))[lab][:, p:-p]


def sdf_km(Z):
    """Signed distance (km) to the BREAK isobath of a denoised Z (h, w; row 0
    = north): positive on the shelf (and land) side, negative seaward."""
    h, w = Z.shape
    f = max(1, w // WORK_W)
    Zs = np.asarray(Z, np.float32)
    if f > 1:
        Zs = Zs[: h - h % f, : w - w % f].reshape(h // f, f, w // f, f).mean(axis=(1, 3))
    # (a rank filter takes one mode, so longitude is wrapped by hand)
    Zs = median_filter(np.concatenate([Zs[:, -2:], Zs, Zs[:, :2]], 1), size=3, mode="nearest")[:, 2:-2]
    Zs = gaussian_filter(Zs, 0.8, mode=("nearest", "wrap"))
    Zs = np.where(_hollows(Zs), BREAK + 12.0, Zs)
    hh, ww = Zs.shape
    inside = Zs > BREAK
    dy = 180.0 / hh * KM_PER_DEG
    lat = 90.0 - (np.arange(hh) + 0.5) * 180.0 / hh
    din = np.zeros((hh, ww), np.float32)
    dout = np.zeros((hh, ww), np.float32)
    band, pad = 64, 48
    for b0 in range(0, hh, band):
        b1 = min(hh, b0 + band)
        y0, y1 = max(0, b0 - pad), min(hh, b1 + pad)
        lc = float(lat[(b0 + b1) // 2])
        dx = dy * max(np.cos(np.radians(lc)), 0.05)
        m3 = np.concatenate([inside[y0:y1]] * 3, 1)
        din[b0:b1] = distance_transform_edt(m3, sampling=(dy, dx))[b0 - y0:b1 - y0, ww:2 * ww]
        dout[b0:b1] = distance_transform_edt(~m3, sampling=(dy, dx))[b0 - y0:b1 - y0, ww:2 * ww]
    sdf = np.where(inside, din - 0.5 * dy, -(dout - 0.5 * dy))
    # sub-texel near the isobath: the linear estimate from the local gradient
    gy, gx = np.gradient(Zs)
    cl = np.maximum(np.cos(np.radians(lat)), 0.05)[:, None]
    g = np.hypot(gx / (dy * cl), gy / dy)                         # m per km
    lin = (Zs - BREAK) / np.maximum(g, 1.0)
    wgt = np.clip(1.0 - np.abs(sdf) / (2.0 * dy), 0.0, 1.0) * (g > 3.0)
    sdf = wgt * np.clip(lin, -2.0 * dy, 2.0 * dy) + (1.0 - wgt) * sdf
    sdf = np.clip(sdf, -RANGE_KM, RANGE_KM)
    if f > 1:
        sdf = zoom(sdf, (h / hh, w / ww), order=1, mode="grid-wrap")
    return sdf.astype(np.float32)


SMOOTH_KM = 16.0        # the isobath is read from a floor smoothed this far...
GENTLE_KM = 48.0        # ...and this far where it falls less than ~3 m a km (one code of `_e` is ~19 m there)
LEDGE_KM = 7.0          # the narrowest shelf a coast may have
GENTLE_M = 8.0          # metres of depth one encoded km may stand for


def _smooth(Z, fine):
    """The floor the 3.33 isobath is read from: (Z smoothed, dy km)."""
    from coast_edge import _blur
    h, w = Z.shape
    f = max(1, w // WORK_W)
    Zs = np.asarray(Z, np.float32)
    if f > 1:
        Zs = Zs.reshape(h // f, f, w // f, f).mean(axis=(1, 3))
    Zs = np.clip(Zs, -900.0, 120.0)          # neither an abyss nor a coast range may drag the line
    Zs = median_filter(np.concatenate([Zs[:, -2:], Zs, Zs[:, :2]], 1), size=3, mode="nearest")[:, 2:-2]
    a = _blur(Zs, SMOOTH_KM * fine)
    b = _blur(Zs, GENTLE_KM * fine)
    dy = 180.0 / a.shape[0] * KM_PER_DEG
    cl = np.maximum(np.cos(np.radians(90.0 - (np.arange(a.shape[0]) + 0.5) * 180.0 / a.shape[0])), 0.05)[:, None]
    gy, gx = np.gradient(b)
    g = np.hypot(gx / (dy * cl), gy / dy)
    t = np.clip((g - 1.5) / 3.0, 0.0, 1.0)
    return (b + (a - b) * t * t * (3 - 2 * t)).astype(np.float32), dy


def _filled(Zs):
    """Closed hollows lifted onto their shelf, rim and all: cut off at the
    isobath alone, the rim of each stayed as a dark ring (3.33)."""
    m = _hollows(Zs)
    if not m.any():
        return Zs
    r = 5
    q = np.concatenate([m[:, -r:], m, m[:, :r]], 1)
    k = gaussian_filter(binary_dilation(q, np.ones((3, 3)), iterations=3).astype(np.float32), 1.2)[:, r:-r]
    k = np.clip((k - 0.15) / 0.6, 0.0, 1.0)
    return Zs + k * (np.maximum(Zs, BREAK + 90.0) - Zs)


def edge(Z, fine=1.0, out_shape=None):
    """The shelf edge as shipped from 3.33: the signed distance, but never more
    than the depth's own distance from the isobath at GENTLE_M metres a unit.
    Both vanish on the same line. On a real slope the distance is the smaller
    and the edge is crisp; where an epicontinental floor sinks through -180 m
    at a metre a km the units come slowly, and the shader's fixed-width edge
    spreads over tens of km: no line is drawn where the ground has none."""
    h, w = out_shape or Z.shape
    Zs, dy = _smooth(Z, fine)
    Zs = _filled(Zs)
    d = sdf_km(Zs)
    dep = (Zs - BREAK) / GENTLE_M
    s = np.where(np.abs(dep) < np.abs(d), dep, np.sign(dep) * np.abs(d))
    # Every coast keeps a narrow shelf: the smoothing would sink a small arc
    # island's ledge and leave its beach standing in the abyss.
    from coast_edge import sdf_km as coast_km
    c = coast_km(Z)[0]
    if c.shape != s.shape:
        fy, fx = c.shape[0] // s.shape[0], c.shape[1] // s.shape[1]
        c = c.reshape(s.shape[0], fy, s.shape[1], fx).mean(axis=(1, 3))
    s = np.maximum(s, c + LEDGE_KM)
    if s.shape != (h, w):
        s = zoom(s, (h / s.shape[0], w / s.shape[1]), order=1, mode="grid-wrap")
    return s.astype(np.float32)


def channel(Z, fine=1.0, out_shape=None):
    """uint8 channel for `_w`.B: 1..255 over +/-RANGE_KM, 0 meaning no field.
    `fine` scales the smoothing: 0.5 for today, whose floor is surveyed."""
    s = edge(Z, fine, out_shape)
    return np.clip(np.round(128.0 + s * (127.0 / RANGE_KM)), 1, 255).astype(np.uint8)


def bake_file(wpath):
    """Rewrite B alone in a shipped `_w` or `_wold`; R, G and A are kept."""
    from PIL import Image
    from coast_edge import read_Z
    base = os.path.basename(wpath).rsplit("_", 1)[0]
    a = np.asarray(Image.open(wpath)).copy()
    a[..., 2] = channel(read_Z(os.path.join(os.path.dirname(wpath), base + "_e.avif")),
                        0.5 if base == "phan_0000" else 1.0, a.shape[:2])
    Image.fromarray(a).save(wpath, "WEBP", lossless=True, exact=True, method=6)
    return os.path.basename(wpath)


if __name__ == "__main__":
    # python3 build/shelf_edge.py [name ...]   e.g. phan_0420 (all without names)
    from multiprocessing import Pool
    F = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "web", "fields")
    fs = sorted(glob.glob(os.path.join(F, "*_w.webp")) + glob.glob(os.path.join(F, "*_wold.webp")))
    fs = [f for f in fs if "phan_0000_" not in f]            # today's is surveyed: present_coast.py
    if sys.argv[1:]:
        fs = [f for f in fs if os.path.basename(f).rsplit("_", 1)[0] in sys.argv[1:]]
    with Pool(4) as p:
        for i, n in enumerate(p.imap_unordered(bake_file, fs), 1):
            if i % 25 == 0 or i == len(fs):
                print("%d of %d" % (i, len(fs)), flush=True)
