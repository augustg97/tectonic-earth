"""Drowned plates that the source left dead flat (3.29).

    python flat_plates.py [--ages 245,550] [--part k/n] [--show DIR] | --check | --join

At some keyframes a block of drowned crust was filled with ONE depth: 1.3 million
km2 north of Laurentia at 245 Ma stand at -847 m to the metre, and at 545 and 550
Ma, where two reconstructions are blended, whole margins do. The shader draws
such a plate as what it is, a pale sheet with a ruled edge, next to deep water.

Each becomes a margin: the depth is taken from the ground round it (a harmonic
fill, so it falls from the shelf on one side to the deep on the other) with
crust-fixed relief on top, and it never reaches the surface. A plate counts when
its depth changes by less than a code over 90 km and it covers more than AREA;
a keyframe is touched when its plates add up to SUM.
Order: after map_seams.py and old_floor.py. Then rederive_fields.py --ages ...
"""
import json
import os
import sys

import numpy as np
from PIL import Image

import crust_frame as CF
import ground as G
import inland_seas as S
import map_seams as MS

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, "flat_plates.json")
AGES = [a for a in range(25, 1001, 5)]
AREA, SUM = 1.8e5, 5e5                                                        # km2: one plate, and all of a keyframe's
root = lambda z: np.sign(z) * np.sqrt(np.abs(z))


def plates(Z):
    """The flat drowned plates, on the half grid."""
    from scipy.ndimage import label, maximum_filter, minimum_filter
    h, w = G.GH, G.GW
    c = np.round(root(Z[::Z.shape[0] // h, ::Z.shape[1] // w] / 8000.0) * 127.5)
    z = np.sign(c) * (c / 127.5) ** 2 * 8000
    md = ("nearest", "wrap")
    flat = (maximum_filter(c, 5, mode=md) - minimum_filter(c, 5, mode=md) <= 1) & (z < -250) & (z > -1550)
    L, n = label(flat)
    for y in np.flatnonzero(flat[:, 0] & flat[:, -1]):
        L[L == L[y, -1]] = L[y, 0]
    a = np.cos(np.radians(90 - (np.arange(h) + .5) / h * 180)) * (40030 / w) ** 2
    s = np.bincount(L.ravel(), np.repeat(a, w), minlength=n + 1)
    keep = s > AREA
    keep[0] = False
    return keep[L], float(s[keep].sum())


def apply(Z, age):
    from scipy.ndimage import binary_dilation, gaussian_filter, zoom
    m, area = plates(Z)
    if area < SUM:
        return Z, 0.0
    h, w = m.shape
    zl = G._down(Z)
    wide = np.concatenate([m[:, -40:], m, m[:, :40]], 1)
    near = binary_dilation(wide, iterations=6)[:, 40:-40]
    level = gaussian_filter(np.where(m, zl, 0), 8, mode=("nearest", "wrap")) / np.maximum(gaussian_filter(m.astype(np.float32), 8, mode=("nearest", "wrap")), 1e-3)
    hole = m | (near & (zl < level + 60) & (zl < -200))                        # the plate and the cliff below it, never the shelf above
    # harmonic fill, coarse to fine
    v = root(zl)
    f = None
    for q in (16, 8, 4, 2):
        hh = hole.reshape(h // q, q, w // q, q).mean(axis=(1, 3))
        ok = (~hole).astype(np.float32)
        va = (v * ok).reshape(h // q, q, w // q, q).sum(axis=(1, 3)) / np.maximum(ok.reshape(h // q, q, w // q, q).sum(axis=(1, 3)), 1e-6)
        inn = hh > .5
        if f is None:
            f = np.where(inn, -30.0, va)
        else:
            f = np.where(inn, zoom(f, 2, order=1, mode="grid-wrap", grid_mode=True), va)
        for _ in range(900 if q > 4 else 160):
            u = np.concatenate([f[:1], f[:-1]]); d = np.concatenate([f[1:], f[-1:]])
            f = np.where(inn, .25 * (u + d + np.roll(f, 1, 1) + np.roll(f, -1, 1)), f)
    f = zoom(f, 2, order=1, mode="grid-wrap", grid_mode=True)
    crust = G.Crust(age, near)
    f = f + 4.0 * crust.noise(700, 611) + 2.2 * crust.noise(240, 621) + .9 * crust.noise(80, 631, 2)
    f = np.minimum(f, -13.0)                                                 # 170 m of water at the least
    k = np.clip(gaussian_filter(hole.astype(np.float32), 2.2, mode=("nearest", "wrap")) * 1.7 - .35, 0, 1)
    H, W = Z.shape
    K, F = G._up(k.astype(np.float32), H, W), G._up(f.astype(np.float32), H, W)
    vz = root(Z)
    o = vz + (np.minimum(F, -11) - vz) * K
    o = np.where(Z > -120, vz, o)                                            # coasts and banks stay
    return (np.sign(o) * o * o).astype(np.float32), area


def bake(age, show=None):
    p = G._path(age)
    was = S._digest(p)
    Z = S._read(p)
    out, area = apply(Z, age)
    print("%5d Ma  %.0f thousand km2 of flat plate%s" % (age, area / 1e3, "" if area else ", nothing to do"), flush=True)
    if show:
        os.makedirs(show, exist_ok=True)
        if area:
            np.save(os.path.join(show, "fp_%d.npy" % age), np.stack([Z[::2, ::2], out[::2, ::2]]))
        return
    if area:
        out = MS.ease(out)
        e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
        Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)
    open(os.path.join(HERE, ".flat_plates_%s" % CF.key_name(age)), "w").write(S._digest(p) + " " + was)


def main():
    known = ("--ages", "--part", "--show", "--join", "--check")
    odd = [a for a in sys.argv[1:] if a.startswith("--") and a not in known]
    if odd:
        sys.exit("unknown %s; write --ages A,B with a space" % odd[0])
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    left = {f[13:]: open(os.path.join(HERE, f)).read().split() for f in os.listdir(HERE) if f.startswith(".flat_plates_")}
    mark.update({k: v[0] for k, v in left.items()})
    if "--join" in sys.argv:
        json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
        MS.hand_on({k: (v[1], v[0]) for k, v in left.items()}, STATE)
        [os.remove(os.path.join(HERE, ".flat_plates_" + k)) for k in left]
        return 0
    ages = [int(a) for a in arg("--ages", ",".join(map(str, AGES))).split(",")]
    k, n = [int(x) for x in arg("--part", "0/1").split("/")]
    show = arg("--show", None)
    todo = [a for a in ages if show or mark.get(CF.key_name(a)) != S._digest(G._path(a))]
    if "--check" in sys.argv:
        print("%d of %d keyframes to do" % (len(todo), len(ages)))
        return 1 if todo else 0
    for a in todo[k::n]:
        bake(a, show)
    return 0


if __name__ == "__main__":
    sys.exit(main())
