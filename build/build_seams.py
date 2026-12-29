#!/usr/bin/env python3
"""Write each plate raster's seams into its two spare channels (3.23).

The crust's own texture coordinate is a rigid rotation per plate, so it jumps
where two plates meet, and everything keyed to it jumped with it: a forest
stopped on a ruler-straight line at 58 E at 20 Ma, a sand sea ended on a
staircase at 300 Ma. The shader now reads both plates' coordinates near a
seam and blends them, and needs two more numbers per cell for that:

    R  the plate slot (build_platefield.py, unchanged)
    G  the slot of the plate across the nearest seam
    B  the distance to that seam, 0..252 for 0..REACH km

A seam counts only where the two rotations put the crust in different places
(more than MIN_KM apart); two slots that move together have none. Runs after
build_platefield.py, build_preframe.py and bake_future_p.py, is idempotent, and
touches nothing but G and B.

    python3 build_seams.py [--jobs N] [age ...]      negative age = future Myr
"""
import json, os, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")
FIELDS = os.path.join(WEB, "fields")
R_KM, REACH, MIN_KM, STEP = 6371.0, 300.0, 60.0, 6
ROT = json.load(open(os.path.join(WEB, "platerot.json")))["rot"]


def path_of(age):
    tag = "fut" if age < 0 else ("phan" if age <= 540 else "pre")
    return os.path.join(FIELDS, "%s_%04d_p.webp" % (tag, abs(age)))


def rotmat(q):
    a = np.asarray(q[:3], float); n = np.linalg.norm(a)
    if n < 1e-9 or q[3] == 0:
        return np.eye(3)
    a /= n; K = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + np.sin(q[3]) * K + (1 - np.cos(q[3])) * K @ K


def seams(slot, quats):
    h, w = slot.shape
    lon = np.radians((np.arange(w) + 0.5) / w * 360 - 180)
    lat = np.radians(90 - (np.arange(h) + 0.5) / h * 180)
    LO, LA = np.meshgrid(lon, lat)
    X = np.stack([np.cos(LA) * np.cos(LO), np.cos(LA) * np.sin(LO), np.sin(LA)], -1)
    M = np.stack([rotmat(quats[k]) if k < len(quats) else np.eye(3) for k in range(256)])
    other = slot.copy()
    dist = np.full((h, w), REACH)
    half = 0.5 * np.pi * R_KM / h
    pairs = set()
    for a, b in ((slot, np.roll(slot, -1, 1)), (slot[:-1], slot[1:])):
        m = a != b
        pairs |= set(map(tuple, np.unique(np.stack([a[m], b[m]], 1), axis=0)))
    pairs |= {(b, a) for a, b in pairs}
    r = 2 * np.sin(0.5 * (REACH + half) / R_KM)
    for a, b in sorted(pairs):
        nb = np.zeros((h, w), bool); ma, mb = slot == a, slot == b
        nb |= mb & (np.roll(ma, 1, 1) | np.roll(ma, -1, 1))
        nb[1:] |= mb[1:] & ma[:-1]; nb[:-1] |= mb[:-1] & ma[1:]
        P = X[nb]
        gap = np.linalg.norm(P @ M[a].T - P @ M[b].T, axis=1) * R_KM
        P = P[gap > MIN_KM]
        if not len(P):
            continue
        d, _ = cKDTree(P).query(X[ma], distance_upper_bound=r)
        d = np.where(np.isfinite(d), 2 * np.arcsin(np.clip(d / 2, 0, 1)) * R_KM - half, REACH)
        cur = dist[ma]; t = d < cur
        o = other[ma]; o[t] = b; other[ma] = o
        dist[ma] = np.where(t, np.maximum(d, 0), cur)
    B = np.round(dist / REACH * 252 / STEP) * STEP
    return other, B.astype(np.uint8)


def bake(age):
    p = path_of(age); q = ROT.get(str(age))
    slot = np.asarray(Image.open(p).convert("RGB"))[..., 0]
    if q is None:
        o, b = slot, np.full_like(slot, 252)
    else:
        o, b = seams(slot, q)
    tmp = p + ".tmp"
    Image.fromarray(np.dstack([slot, o, b])).save(tmp, "WEBP", lossless=True, method=6)
    back = np.asarray(Image.open(tmp).convert("RGB"))
    assert (back[..., 0] == slot).all() and (back[..., 1] == o).all() and (back[..., 2] == b).all()
    os.replace(tmp, p)
    return age, os.path.getsize(p), float((b < 252).mean())


if __name__ == "__main__":
    a = sys.argv[1:]; jobs = 4
    if "--jobs" in a:
        i = a.index("--jobs"); jobs = int(a[i + 1]); del a[i:i + 2]
    ages = [int(x) for x in a] or [x for x in range(-250, 1001, 5) if os.path.exists(path_of(x))]
    tot = 0
    with ProcessPoolExecutor(jobs) as ex:
        for age, sz, f in ex.map(bake, ages):
            tot += sz
            print("%5d  %5.1f kB  %4.1f%% of cells near a seam" % (age, sz / 1024, 100 * f), flush=True)
    print("total %.1f MB in %d files" % (tot / 1e6, len(ages)))
