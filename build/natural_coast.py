"""COASTS WITHOUT CORNERS (3.51): the shipped `_e`, 20-1000 Ma and the future.

    python3 natural_coast.py [--jobs 4] [--check] [--ages A,B] [--show A DIR]

WHY. The source maps are drawn on a coarse grid: islands of 100 to 400 km at 228
and 100 Ma are boxes, bays end in right angles, and the low plains of 30-90 Ma
carry a print screen, single cells a few metres lower every three or four cells,
which drew as rows of dimples (Australia, 50 Ma). `coast_edge.py` rounds a
coast by 15 km but keeps small islands as the map has them, and the shader bends
a coast by what is finer than 60 km, so the boxes stayed.

WHAT.
  RULED   the whole shelf and low ground is shifted by crust-bound noise of 190, 90
          and 45 km, 15 km in all (20-285 Ma; older and future maps have had this
          from ground.py and future_ground.py). Both shores of a narrow island move
          together, so it bends where the next step could only nibble, and so do the
          ruled edges of banks and shelves.
  DOTS    a pit of one to three cells on low ground, a few codes deep, takes the
          median of its surroundings.
  CORNERS the signed distance to the coast is smoothed over ~28 km, and bent by
          crust-bound noise of 210, 95 and 45 km. Both are held to a share of the
          landmass's (or strait's) own half-width, so nothing narrow goes under,
          and each landmass keeps its area. Where a cell changes sides it takes a
          few metres of height or depth, rising with the distance from the line.
Not touched: 0-15 Ma (today's coast is surveyed, the last ages are nearly so),
ground that rises over 900 m at the coast, south of 75 S and north of 80 N.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ground as G
import inland_seas as S

STATE = os.path.join(S.WEB, "natural_coast.json")
AGES = [a for a in range(-250, 1001, 5) if a < 0 or a >= 20]
KM = 180.0 / 2048 * 111.2
PUSH = ((190, 13, 851), (90, 6.5, 871), (45, 3, 891))         # cell km, rms km, seed
PUSHED = ([-1, 15, 30, 150, 225, 285, 290], [0, 0, 1, 1, .7, .4, 0])
BANDS = ((210, 1.0, 811), (95, .75, 821), (45, .45, 831))


def dots(Z):
    from scipy.ndimage import label, median_filter
    e = np.sign(Z) * np.sqrt(np.abs(Z) / 8000.0) * 127.5
    m = median_filter(e, 5, mode="wrap")
    d = e - m
    odd = (m > 0) & (m < 32) & (e > -18) & (np.abs(d) > 1.5)
    for sign in (-1, 1):
        lab, _n = label(odd & (d * sign > 0))
        n = np.bincount(lab.ravel())
        take = (lab > 0) & (n[lab] <= 3)
        e = np.where(take, m, e)
    # the print screen proper: whatever lies under a plain that is otherwise dead flat
    from scipy.ndimage import percentile_filter
    m = median_filter(e, 7, mode="wrap")
    top = percentile_filter(e, 80, 7, mode="wrap")
    pit = (m > 0) & (m < 20) & (top - m < 1.6) & (e < m - 1.0) & (e > -18)
    e = np.where(pit, m, e)
    return (np.sign(e) * (e / 127.5) ** 2 * 8000).astype(np.float32)


def push(Z, age):
    s = float(np.interp(age, *PUSHED))
    if s <= 0:
        return Z
    H, W = Z.shape
    z = G._down(Z)
    km = 180.0 / G.GH * 111.2
    reach = G._g((z > -1200).astype(np.float32), 120 / km) > .02
    low = 1 - .85 * G._smooth((G._g(z, 1.5) - 300) / 600)
    shore = G._smooth(G._g((z > -1200).astype(np.float32), 100 / km) * 2.2 - .1)
    d = G.Crust(age, reach).push(PUSH) * (s * low * shore)
    d = np.stack([G._g(c, 1.0) for c in d])
    row = np.flatnonzero(G._up((np.abs(d).sum(0) > 1e-6).astype(np.float32), H, W).ravel() > 0)
    lo = np.radians((np.arange(W) + .5) / W * 360 - 180)
    la = np.radians(90 - (np.arange(H) + .5) / H * 180)
    a, b = lo[row % W], la[row // W]
    P = np.stack([np.cos(b) * np.cos(a), np.cos(b) * np.sin(a), np.sin(b)])
    for c in range(3):
        P[c] += G._up(d[c], H, W).ravel()[row]
    e = np.sign(Z) * np.sqrt(np.abs(Z))
    out = e.copy().ravel()
    out[row] = G._look(e, P)
    out = out.reshape(H, W)
    return (np.sign(out) * out * out).astype(np.float32)


def _dist(M):
    """Distance in km, + inside M; rows are stretched to the ground in bands."""
    import present_coast as PC
    return PC.signed_km(M)


def _blur(a, km):
    import coast_edge as CE
    return CE._blur(a.astype(np.float32), km)


def apply(Z, age):
    H, W = Z.shape
    Z = push(dots(np.array(Z, np.float32)), age)
    land = Z > 0
    sd = np.clip(_dist(land), -60, 60)
    near = np.abs(sd) < 58
    # half-widths: how far this landmass, or this water, reaches from its shore
    wide = np.minimum(_reach(np.maximum(sd, 0)), 60)
    wet = np.minimum(_reach(np.maximum(-sd, 0)), 60)
    room = np.minimum(np.maximum(wide, 6), np.maximum(wet, 6))
    small = G._down(room)
    C = G.Crust(age, _wide_mask(G._down(near.astype(np.float32)) > 0))
    n = sum(w * C.noise(km, seed) for km, w, seed in BANDS) / 1.33
    bend = G._up((n * np.minimum(16, .30 * small)).astype(np.float32), H, W)
    soft = np.clip(room / 40, .25, 1)
    smooth = soft * _blur(sd, 30) + (1 - soft) * _blur(sd, 12)
    to = smooth + bend
    lat = 90 - (np.arange(H) + .5) / H * 180
    lim = (np.clip((lat + 75) / 5, 0, 1) * np.clip((80 - lat) / 5, 0, 1))[:, None]
    hi = np.clip((_blur(np.clip(Z, 0, 2000), 25) - 500) / 400, 0, 1)
    w = lim * (1 - hi) * float(np.interp(age, [-250, -15, -5, 15, 35, 1000], [1, 1, .3, .2, 1, 1]))      # the nearest ages are nearly surveyed
    to = sd + (to - sd) * w
    to = _keep_area(land, sd, to)
    new = to > 0
    up = 3 + .9 * np.clip(to, 0, 40)
    dn = -(5 + 1.1 * np.clip(-to, 0, 40))
    out = np.where(new & ~land, up, np.where(~new & land, dn, Z))
    # where the line has moved outward the old shore must not stay as a step, nor a cliff where it has moved in
    cut = new & land & (to < sd - 2)
    out = np.where(cut, np.minimum(Z, np.maximum(4 + 14 * to, Z * np.clip(to / 30, 0, 1))), out)
    return _bed(out, land & ~new, age).astype(np.float32)


def _bed(out, drowned, age):
    """Where land went under, its flat bed must not end in a step along the old shore:
    the bed there and the floor beside it become one slope. From 290 to 650 Ma the step
    is under ten metres and nothing is done."""
    w = float(np.interp(age, [285, 290, 650, 655], [1, 0, 0, 1]))
    if w <= 0 or not drowned.any():
        return out
    sea = out <= 0
    f = sea.astype(np.float32)
    d = np.sqrt(np.maximum(-out, 0))                # as the file codes it: a cliff to 4,000 m must not pull the bed down with it
    d = np.minimum(d, 17)
    mean = _blur(d * f, 28) / np.maximum(_blur(f, 28), .02)
    k = w * np.clip(_blur(drowned.astype(np.float32), 28) * 3.5, 0, 1)
    k = np.where(-out > 17 * 17, 0, k)
    b = np.maximum(d + (mean - d) * k, 1.6)
    return np.where(sea & (k > .01), -b * b, out)


def _wide_mask(m):
    from scipy.ndimage import maximum_filter
    return maximum_filter(m, 9, mode="wrap")


def _reach(d):
    """The largest distance from the shore within ~60 km, smooth."""
    from scipy.ndimage import maximum_filter
    q = d[::4, ::4]
    q = maximum_filter(q, 5, mode="wrap")
    r = G._g(q, 1.2)
    return np.repeat(np.repeat(r, 4, 0), 4, 1)


def _keep_area(land, sd, to):
    """A landmass smaller than ~0.6 M km2 is moved out or in until it has the area it had."""
    from scipy.ndimage import find_objects, label
    H, W = land.shape
    lab, n = label(land, structure=np.ones((3, 3), bool))
    c = np.cos(np.radians(90 - (np.arange(H) + .5) / H * 180))
    size = np.bincount(lab.ravel(), np.broadcast_to(c[:, None], (H, W)).ravel(), n + 1) * KM * KM
    out = to.copy()
    for i, s in enumerate(find_objects(lab), 1):
        if s is None or size[i] > 6e5 or size[i] < 300:
            continue
        p = 8
        y0, y1 = max(0, s[0].start - p), min(H, s[0].stop + p)
        x0, x1 = max(0, s[1].start - p), min(W, s[1].stop + p)
        me = lab[y0:y1, x0:x1] == i
        mine = me | ((sd[y0:y1, x0:x1] <= 0) & (_near(me)))
        t = to[y0:y1, x0:x1]
        cw = c[y0:y1, None] * np.ones_like(t) * KM * KM
        lo, hi = -25.0, 25.0
        for _ in range(12):
            m = .5 * (lo + hi)
            if (cw * (mine & (t + m > 0))).sum() < size[i]:
                lo = m
            else:
                hi = m
        m = .5 * (lo + hi)
        fade = np.clip(1 - np.abs(t) / 45, 0, 1)
        out[y0:y1, x0:x1] = np.where(mine, t + m * np.maximum(fade, .3), out[y0:y1, x0:x1])
    return out


def _near(m):
    from scipy.ndimage import binary_dilation
    return binary_dilation(m, iterations=4)


def _write(p, out):
    from PIL import Image
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    Image.fromarray((np.clip(e, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)


def _one(age):
    p = G._path(age)
    Z = S._read(p)
    out = apply(Z, age)
    _write(p, out)
    c = np.cos(np.radians(90 - (np.arange(Z.shape[0]) + .5) / Z.shape[0] * 180))[:, None]
    f = lambda m: float((c * m).sum() / (c.sum() * Z.shape[1]) * 100)
    print("%5d Ma: land %.2f%% -> %.2f%%, became land %.2f, became sea %.2f" % (age, f(Z > 0), f(out > 0), f((Z <= 0) & (out > 0)), f((Z > 0) & (out <= 0))), flush=True)
    return age, S._digest(p)


def main():
    from concurrent.futures import ProcessPoolExecutor
    import crust_frame as CF
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    want = [int(a) for a in arg("--ages", ",".join(map(str, AGES))).split(",")]
    todo = [a for a in want if mark.get(CF.key_name(a)) != S._digest(G._path(a))]
    print("%d keyframes to do, %d done" % (len(todo), len(want) - len(todo)), flush=True)
    if "--check" in sys.argv:
        return 1 if todo else 0
    was = {a: S._digest(G._path(a)) for a in todo}
    with ProcessPoolExecutor(int(arg("--jobs", 4))) as ex:
        for a, e in ex.map(_one, todo):
            k = CF.key_name(a)
            mark[k] = e
            G._hand_on(k, was[a], e)
            json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
