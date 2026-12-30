"""The poles and the date line of the source grids, mended (3.29).

    python map_seams.py [--ages 100,400] [--part k/n] [--check | --join]

A map drawn on a latitude-longitude grid has two places where its sides meet.

  THE DATE LINE. The source's two edge columns disagree by up to a few hundred
  metres at nearly every age, and at 100 Ma a mountain range stops there at a
  cliff that runs from the pole to 60 degrees. The step in each row is shared
  out over 260 km of each side, so the ground slopes where it broke.
  THE POLES. Ranges and shores drawn a few cells wide in longitude become rays
  that meet at the pole like the blades of a pinwheel (the South Pole from 540
  to 390 Ma and round 100 Ma). Inside 13 degrees the ground is rebuilt: the
  smooth height of the ground around, the same on every bearing, with relief as
  strong as the map has just outside, made by a noise fixed to the crust. Land
  stays land and sea stays sea, except where a ray was the shore.

Once per file (map_seams.json). Before old_floor.py and future_ground.py, then
rederive_fields.py. Today is not touched: its poles are surveyed.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

import crust_frame as CF
import ground as G
import inland_seas as S

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, "map_seams.json")
AGES = [a for a in range(-250, 1001, 5) if a]
KM = 260.0


def dateline(v):
    """v: signed square root of the height, rows north to south."""
    H, W = v.shape
    lat = np.radians(90 - (np.arange(H) + .5) / H * 180)
    step = v[:, 0] - v[:, -1]
    slope = .25 * (v[:, 1] - v[:, 0] + v[:, -1] - v[:, -2]) * 2
    s = step - np.clip(slope, -np.abs(step), np.abs(step)) * .5
    s = np.where(np.sign(step) != np.sign(s), 0, s)
    from scipy.ndimage import gaussian_filter1d
    s = gaussian_filter1d(s, 1.0)
    n = np.clip(KM / (40030 / W * np.maximum(np.cos(lat), .02)), 3, W // 5)[:, None]        # cells
    k = np.arange(W // 5)[None]
    r = np.clip(1 - (k + .5) / n, 0, 1) ** 1.5
    v = v.copy()
    v[:, :W // 5] -= .5 * s[:, None] * r
    v[:, ::-1][:, :W // 5] += .5 * s[:, None] * r
    return v, float(np.abs(s).mean() * 127.5)


def pole(Z, age, sign):
    """One cap, on a plane that has no centre, and back."""
    from scipy.ndimage import gaussian_filter, map_coordinates
    H, W = Z.shape
    n, reach = 900, 26.0                                                   # 6.4 km a cell
    q = (np.arange(n) + .5) / n * 2 - 1
    X, Y = np.meshgrid(q * reach, q * reach)
    r, lo = np.hypot(X, Y), np.degrees(np.arctan2(X, Y))
    look = lambda A, rr, ll: map_coordinates(np.concatenate([A[:, -3:], A, A[:, :3]], 1),
                                             [np.clip((rr if sign > 0 else 180 - rr) / 180 * A.shape[0] - .5, 0, A.shape[0] - 1),
                                              ((ll + 180) / 360 * A.shape[1] - .5) % A.shape[1] + 3], order=1, mode="nearest")
    z = np.clip(look(Z, np.minimum(r, 60), lo), -4500, 3500).astype(np.float32)
    v = np.sign(z) * np.sqrt(np.abs(z))
    # is there a pinwheel? along a ring at 4 degrees the ground changes faster than on one at 16
    t = np.linspace(-180, 180, 720, endpoint=False)
    a4 = look(Z, np.full(720, 3.0), t); ref = [look(Z, np.full(720, x), t) for x in (13.0, 17.0, 21.0)]
    km = lambda x: 111.2 * np.sin(np.radians(x)) * 180 / np.pi * np.pi / 360
    rough = lambda a, x: float(np.abs(np.diff(np.sign(a) * np.sqrt(np.abs(a)))).mean() / max(km(x), .1))
    wheel = rough(a4, 3.0) / max(np.median([rough(b, x) for b, x in zip(ref, (13., 17., 21.))]), .02)
    if wheel < 1.4 or a4.max() < -1500:
        return Z, wheel
    cell = 2 * reach * 111.2 / n
    sm = gaussian_filter(v, 300 / cell, mode="nearest")
    # heights near the centre come from the ring round it, evenly
    ring = np.exp(-((r - 14) / 3.5) ** 2)
    far = gaussian_filter(v * ring, 420 / cell) / np.maximum(gaussian_filter(ring, 420 / cell), 1e-4)
    c = np.clip((9 - r) / 8, 0, 1)
    sm = sm * (1 - .55 * c) + far * .55 * c
    amp = np.sqrt(gaussian_filter(((v - gaussian_filter(v, 90 / cell)) * (np.abs(r - 15.5) < 4)) ** 2, 300 / cell)
                  / np.maximum(gaussian_filter((np.abs(r - 15.5) < 4).astype(np.float32), 300 / cell), 1e-3))
    lat = sign * (90 - r)
    P = CF.unit(lo, lat).reshape(-1, 3)
    slot = CF._slots(age)
    sy = np.clip(((90 - lat) / 180 * slot.shape[0]).astype(int), 0, slot.shape[0] - 1)
    sx = ((lo + 180) / 360 * slot.shape[1]).astype(int) % slot.shape[1]
    M = CF._mats(age)
    k = np.minimum(slot[sy, sx], len(M) - 1).ravel()
    home = np.bincount(k[(r < 13).ravel()]).argmax()                       # one frame for the whole cap: no seam at the pole
    import precambrian as PRE
    C = (P @ M[home].T).T
    f = sum(w * (PRE.fbm3(C * (6371.0 / s), 901 + i, octaves=3) - .5) / .13 for i, (s, w) in enumerate(((620, .75), (210, .6), (75, .4))))
    new = sm + f.reshape(n, n) * np.clip(amp, 1.2, 14)
    side = np.sign(gaussian_filter(np.sign(v), 80 / cell))
    calm = np.where(side > 0, np.maximum(new, 4.0 + 2.2 * np.clip(f.reshape(n, n), -1.2, 3)), np.minimum(new, -3.0))
    new = np.where(np.abs(gaussian_filter(np.sign(v), 80 / cell)) > .35, calm, new)
    out = np.sign(new) * new * new
    # back on the grid
    rows = np.arange(int(18 / 180 * H)) if sign > 0 else np.arange(H - int(18 / 180 * H), H)
    rr = np.abs((rows + .5) / H * 180 - (0 if sign > 0 else 180))[:, None]
    ll = np.radians((np.arange(W) + .5) / W * 360 - 180)[None]
    b = map_coordinates(out, [(rr * np.cos(ll) / reach + 1) / 2 * n - .5, (rr * np.sin(ll) / reach + 1) / 2 * n - .5], order=1)
    w = np.clip((14.0 - rr) / 6.0, 0, 1)
    w = w * w * (3 - 2 * w)
    Z = Z.copy()
    Z[rows] = Z[rows] * (1 - w) + b * w
    return Z, wheel


def wander(Z, age):
    """85-125 Ma: the source's halves end in different things at the date line, so a
    coast and a range run dead straight down it from both poles. The ground there
    is read through a displacement of a few hundred km, fixed to the crust."""
    s = float(np.interp(age, [80, 90, 115, 130], [0, 1, 1, 0]))
    if s <= 0:
        return Z
    H, W = Z.shape
    V = G._sphere()
    lat = np.degrees(np.arcsin(V[2]))
    away = np.abs(V[1]) * 6371 + 9e3 * (V[0] > 0)                            # km from the date line's plane
    m = np.exp(-(away / 520) ** 2) * G._smooth((np.abs(lat) - 48) / 12) * s
    # near the pole that plane is everyone's: fade the far side in smoothly
    C = G.Crust(age, m > .01)
    d = C.push(((900, 230, 951), (380, 120, 961), (160, 50, 971), (70, 18, 981))) * G._g(m.astype(np.float32), 2)
    row = np.flatnonzero(G._up((np.abs(d).sum(0) > 1e-6).astype(np.float32), H, W).ravel() > 0)
    lo, la = np.radians((row % W + .5) / W * 360 - 180), np.radians(90 - (row // W + .5) / H * 180)
    P = np.stack([np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)])
    for c in range(3):
        P[c] += G._up(d[c], H, W).ravel()[row]
    out = Z.copy().ravel()
    out[row] = G._look(Z, P)
    return out.reshape(H, W)


def ease(Z, limit=5000.0):
    """No step over `limit` between neighbours: a push that crowds a steep margin
    makes one, and audit_dem_spikes counts it. Only the cells round it move."""
    from scipy.ndimage import binary_dilation, gaussian_filter
    for _ in range(6):
        a = np.abs(np.diff(np.concatenate([Z, Z[:, :1]], 1), axis=1)) > limit
        b = np.abs(np.diff(Z, axis=0)) > limit
        m = a | np.roll(a, 1, 1)
        m[:-1] |= b
        m[1:] |= b
        if not m.any():
            break
        w = gaussian_filter(binary_dilation(m, iterations=2).astype(np.float32), .8)
        Z = Z + (gaussian_filter(Z, 1.0, mode=("nearest", "wrap")) - Z) * np.clip(w, 0, 1)
    return Z.astype(np.float32)


def apply(Z, age):
    Z = wander(Z, age)
    v, s = dateline(np.sign(Z) * np.sqrt(np.abs(Z) / 8000.0))
    Z = (np.sign(v) * v * v * 8000.0).astype(np.float32)
    Z, n = pole(Z, age, 1)
    Z, p = pole(Z, age, -1)
    return Z, "date line %.2f codes, pinwheel N %.1f S %.1f" % (s, n, p)


def bake(age, show=None):
    p = G._path(age)
    was = S._digest(p)
    Z = S._read(p)
    out, say = apply(Z, age)
    print("%5d Ma  %s  land %.2f%% -> %.2f%%" % (age, say, 100 * (Z >= 0).mean(), 100 * (out >= 0).mean()), flush=True)
    if show:
        np.save(os.path.join(show, "ms_%d.npy" % age), out)
        return
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)
    open(os.path.join(HERE, ".map_seams_%s" % CF.key_name(age)), "w").write(S._digest(p) + " " + was)


def main():
    odd = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--ages", "--part", "--show", "--join", "--check")]
    if odd:
        sys.exit("unknown %s; write --ages A,B with a space" % odd[0])    # read as no --ages, it would do every one
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    left = {f[11:]: open(os.path.join(HERE, f)).read().split() for f in os.listdir(HERE) if f.startswith(".map_seams_")}
    mark.update({k: v[0] for k, v in left.items()})
    if "--join" in sys.argv:
        json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
        hand_on({k: (v[1], v[0]) for k, v in left.items()}, STATE)
        [os.remove(os.path.join(HERE, ".map_seams_" + k)) for k in left]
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


def hand_on(moved, own):
    """Every script that edits an _e remembers the file it wrote. After another
    one has changed it, move their marks along, or they would run again on top."""
    for q in [os.path.join(S.WEB, n) for n in ("ground.json", "inland_seas.json", "cimmeria.json", "tibet.json")] + \
             [os.path.join(HERE, n) for n in ("map_seams.json", "old_floor.json", "flat_plates.json", "future_ground.json")]:
        if q == own or not os.path.exists(q):
            continue
        m = json.load(open(q))
        for k, (was, now) in moved.items():
            if m.get(k) == was:
                m[k] = now
        json.dump(m, open(q, "w"), indent=0, sort_keys=True)


if __name__ == "__main__":
    sys.exit(main())
