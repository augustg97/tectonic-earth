"""DROWNED VALLEYS' GUIDE (3.22): the alpha channel of every `_w` field.

WHY. A fjord is 2-6 km wide and the grid is ~10-20 km, so the inlets
themselves are drawn per pixel (the DROWNED VALLEYS block of index__FRAG). What the shader
cannot find out per pixel is WHERE they belong: how far inland this point is
(the baked coast distance in the green stops at 32 km, and is multiplied up
round protected features) and how rugged the coast behind the shore is. The
first version read both from the local slope and drew inlets in patches, with
gaps wherever one valley side happened to face inland.

WHAT. One smooth number, F = G * (1 - d / REACH_KM): d the true ground
distance to the sea (0 at the coast, negative offshore so the field runs
through the shore), G how much relief stands behind the nearest stretch of coast, 0
on a coastal plain and 1 under a real range. Its value says how much further a
drowned valley may run here, its zero is where the last of them ends, and its
gradient is the direction the valleys drain. Only seas count: an inland low
under sea level, or a basin smaller than SEA_MIN_KM2, is not a coast.

ENCODING. alpha = 255 - F/F_MAX * 195, so 255 -- what a file without the
channel decodes to -- is "no drowned valleys", and nothing falls under 60: the
river threads read this file through a 2-D canvas, which premultiplies, and
the lake depth in the red has to survive it.

    python drown_guide.py                 # every `_w`; R, G and B untouched
    python drown_guide.py --ages 0,320    # some (negative = future)
    python drown_guide.py --show 0        # build/verify/drown_0.png
    python drown_guide.py --check         # the channel is there, and RGB is what coast_edge wrote
"""
import glob
import os
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import label, maximum_filter
from scipy.spatial import cKDTree

import coast_edge as CE

FIELDS = CE.FIELDS
W, H = 2048, 1024
REACH_KM = 90.0         # must match DROWN_KM in index__FRAG
OFF_KM = 25.0           # how far offshore F keeps rising
F_MAX = 1.0 + OFF_KM / REACH_KM
SEA_MIN_KM2 = 250e3
SPAN = 195.0
RE = 6371.0


def _grid():
    lat = np.radians(90.0 - (np.arange(H) + 0.5) * 180.0 / H)
    lon = np.radians((np.arange(W) + 0.5) * 360.0 / W)
    cl = np.cos(lat)[:, None]
    return np.stack([cl * np.cos(lon)[None, :], cl * np.sin(lon)[None, :],
                     np.repeat(np.sin(lat)[:, None], W, 1)], -1).astype(np.float32), np.cos(lat)


def guide(Z):
    """F (H, W) from a full-resolution elevation in metres, row 0 north."""
    fy, fx = Z.shape[0] // H, Z.shape[1] // W
    Zs = Z.reshape(H, fy, W, fx)
    frac = (Zs >= 0).mean(axis=(1, 3))
    land = frac >= 0.5
    P, cl = _grid()
    # the seas: water components of real size, joined across the dateline
    lab, n = label(~land, structure=np.ones((3, 3)))
    if n == 0:
        return np.zeros((H, W), np.float32)
    par = np.arange(n + 1)

    def root(i):
        while par[i] != i:
            i = par[i]
        return i
    for r in range(H):
        a, b = lab[r, 0], lab[r, -1]
        if a and b:
            par[root(a)] = root(b)
    lab = np.array([root(i) for i in range(n + 1)])[lab]
    cell = (np.pi * RE / H) * (2 * np.pi * RE / W) * cl
    area = np.bincount(lab.ravel(), weights=np.repeat(cell[:, None], W, 1).ravel(), minlength=n + 1)
    area[0] = 0.0
    sea = area[lab] > SEA_MIN_KM2
    if not sea.any() or sea.all():
        return np.zeros((H, W), np.float32)
    # signed distance to the sea's edge, on the ground
    def edge(M):
        e = M & ~(np.roll(M, 1, 1) & np.roll(M, -1, 1) & np.vstack([M[:1], M[:-1]]) & np.vstack([M[1:], M[-1:]]))
        return e
    half = 0.5 * np.pi * RE / H
    d = np.full((H, W), 999.0, np.float32)
    es = edge(sea)
    q, near = cKDTree(P[es]).query(P[~sea], distance_upper_bound=(REACH_KM + 60.0) / RE, workers=1)
    d[~sea] = np.where(np.isfinite(q), q * RE - half, 999.0)
    q, _ = cKDTree(P[edge(~sea)]).query(P[sea], distance_upper_bound=(OFF_KM + 60.0) / RE, workers=1)
    d[sea] = -np.where(np.isfinite(q), q * RE - half, 999.0)
    # the relief behind the shore: land height at ~25 km, its maximum within
    # ~55 km, smoothed along the coast so one stretch has one character
    zl = np.where(Zs >= 0, Zs, 0.0).mean(axis=(1, 3)).astype(np.float32)
    hz = CE._blur(zl, 18.0)
    R = 55.0 / (np.pi * RE / H)
    hm = np.empty_like(hz)
    for b0 in range(0, H, 32):
        b1 = min(H, b0 + 32)
        c = max(float(cl[(b0 + b1) // 2 if (b0 + b1) // 2 < H else H - 1]), 0.05)
        m = int(np.ceil(R))
        lo, hi = max(0, b0 - m), min(H, b1 + m)
        hm[b0:b1] = maximum_filter(hz[lo:hi], size=(2 * m + 1, 2 * int(min(R / c, W // 8)) + 1),
                                   mode=("nearest", "wrap"))[b0 - lo:b1 - lo]
    hm = CE._blur(hm, 40.0)
    t = np.clip((hm - 70.0) / (480.0 - 70.0), 0.0, 1.0)
    G = np.sqrt(t * t * (3.0 - 2.0 * t))
    # a land cell takes the G of the shore it drains to, so F only ever falls on
    # the way inland; with its own, a low shore under high ground cut its
    # valleys off from the sea
    ce = np.append(G[es], 0.0)
    G[~sea] = ce[np.minimum(near, len(ce) - 1)]
    F = G * (1.0 - np.clip(d, -OFF_KM, 1e3) / REACH_KM)
    F = np.where(d < -OFF_KM, F * np.clip(1.0 - (-d - OFF_KM) / 50.0, 0.0, 1.0), F)
    # F goes below zero inland before it is blurred, or its zero would smear
    F = CE._blur(np.maximum(F, -0.35).astype(np.float32), 11.0)
    return np.clip(F, 0.0, F_MAX).astype(np.float32)


def encode(F):
    # in steps of two codes: under a km of reach, and a tenth off the file
    return np.clip(255 - 2 * np.round(F / F_MAX * SPAN / 2.0), 60, 255).astype(np.uint8)


def bake_file(wpath, mode="write"):
    name = os.path.basename(wpath)
    im = Image.open(wpath)
    if mode == "check":
        a = np.asarray(im.convert("RGBA"))[..., 3]
        return name, im.mode == "RGBA" and a.min() >= 60, float((a < 255).mean() * 100.0)
    Z = CE.read_Z(wpath.replace("_wold.webp", "_e.avif").replace("_w.webp", "_e.avif"))
    a = encode(guide(Z))
    rgb = np.asarray(im.convert("RGB"))
    if rgb.shape[:2] != a.shape:
        a = np.asarray(Image.fromarray(a).resize((rgb.shape[1], rgb.shape[0]), Image.BILINEAR))
    out = np.dstack([rgb, a])
    Image.fromarray(out, "RGBA").save(wpath, "WEBP", lossless=True, exact=True, method=6)
    back = np.asarray(Image.open(wpath).convert("RGBA"))
    assert np.array_equal(back, out), name
    return name, True, float((a < 255).mean() * 100.0)


def _job(args):
    return bake_file(*args)


def main():
    args = sys.argv[1:]
    if "--show" in args:
        age = int(args[args.index("--show") + 1])
        c = [os.path.join(FIELDS, p % abs(age)) for p in (["fut_%04d_e.avif"] if age < 0 else ["phan_%04d_e.avif", "pre_%04d_e.avif"])]
        Z = CE.read_Z([p for p in c if os.path.exists(p)][0])
        F = guide(Z)
        land = Z[::Z.shape[0] // H, ::Z.shape[1] // W] >= 0
        img = np.where(land[..., None], [70, 100, 60], [25, 40, 90]) * (1 - np.clip(F, 0, 1))[..., None]
        img = img + np.clip(F, 0, 1)[..., None] * np.array([255, 190, 60])
        os.makedirs(os.path.join(CE.HERE, "verify"), exist_ok=True)
        out = os.path.join(CE.HERE, "verify", "drown_%d.png" % age)
        Image.fromarray(img.clip(0, 255).astype(np.uint8)).save(out)
        print("wrote", out)
        return 0
    files = sorted(glob.glob(os.path.join(FIELDS, "*_w.webp")) + glob.glob(os.path.join(FIELDS, "*_wold.webp")))
    if "--ages" in args:
        want = set()
        for a in args[args.index("--ages") + 1].split(","):
            a = int(a)
            want |= {"phan_%04d" % a, "pre_%04d" % a} if a >= 0 else {"fut_%04d" % -a}
        files = [f for f in files if os.path.basename(f).rsplit("_", 1)[0] in want]
    mode = "check" if "--check" in args else "write"
    workers = int(args[args.index("-j") + 1]) if "-j" in args else 8
    from multiprocessing import Pool
    bad, tot = [], 0.0
    with Pool(workers) as pool:
        for k, (name, ok, share) in enumerate(pool.imap_unordered(_job, [(f, mode) for f in files])):
            tot += share
            if not ok:
                bad.append(name)
            if len(files) < 12 or k % 25 == 0:
                print("  %-22s guided %5.2f %% of the map" % (name, share), flush=True)
    print("drown_guide: %d files %s, mean %.2f %% of the map guided, %d without the channel  DROWN-GUIDE-DONE"
          % (len(files), "checked" if mode == "check" else "written", tot / max(len(files), 1), len(bad)), flush=True)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
