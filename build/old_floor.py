"""A sea floor with natural variety for 1000-180 Ma (3.29).

    python old_floor.py [--ages 700,520] [--part k/n] [--show DIR]

Almost no ocean crust of these ages survives, so the floor is invented, and it looked
it: large blurred rectangles of lighter and darker water, identical round
seamounts, island chains strung like beads at one spacing, and trenches drawn
as ruled double lines. This keeps the one thing the model does say, the broad
depth of each basin, and draws the rest again the way a surveyed floor is made:

  THE DEEP ITSELF. The basin depths are read back as smooth regional values and
  their borders bent by a few hundred km, so no basin ends in a straight side;
  swells and rises of a few hundred metres lie across them, and flat abyssal
  plain near the continents that feed it.
  VOLCANOES IN CROWDS. Provinces (the Western Pacific, the Mid-Pacific
  Mountains), curved hotspot trails that wander, fork in size and leave gaps,
  and a thin scatter between. Heights follow a power law; plans are lobed and
  stretched; the old ones are planed flat.
  ISLAND ARCS. Where the source strung small round islands across the open sea
  each becomes a few volcanoes of uneven size, some of them drowned.

Every volcano and swell has an address in the crust's own present-day frame
(crust_frame), so the same mountain rides its plate from keyframe to keyframe.
Continents, shelves and any land over 8,000 km2 are not touched. Stamped in
old_floor.json by the digest of the elevation it wrote, so a second run does
nothing and a rebuilt _e is done again. After it: rederive_fields.py for the
ages where islands moved (it prints them).
"""
import json
import os
import sys

import numpy as np
from numba import njit, prange
from PIL import Image

import crust_frame as CF
import ground as G
import inland_seas as S

STATE = os.path.join(G.HERE if hasattr(G, "HERE") else os.path.dirname(os.path.abspath(__file__)), "old_floor.json")
AGES = [a for a in range(180, 1001, 5)]
R = 6371.0
H, W = 2048, 4096


@njit(cache=True)
def _h(i, j, k, s):
    n = (i * 73856093) ^ (j * 19349663) ^ (k * 83492791) ^ (s * 2654435761)
    n &= 0xFFFFFFFF
    n = ((n ^ (n >> 15)) * 2246822519) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 3266489917) & 0xFFFFFFFF
    return ((n ^ (n >> 16)) & 0xFFFFFF) / 16777216.0


@njit(cache=True)
def _vn(x, y, z, s):
    i, j, k = int(np.floor(x)), int(np.floor(y)), int(np.floor(z))
    x -= i; y -= j; z -= k
    x = x * x * x * (x * (6 * x - 15) + 10); y = y * y * y * (y * (6 * y - 15) + 10); z = z * z * z * (z * (6 * z - 15) + 10)
    r = 0.0
    for a in range(2):
        for b in range(2):
            for c in range(2):
                r += _h(i + a, j + b, k + c, s) * (x if a else 1 - x) * (y if b else 1 - y) * (z if c else 1 - z)
    return r - .5


@njit(cache=True, parallel=True)
def _fbm(P, km, seed, octaves, ridged):
    n = P.shape[0]
    out = np.zeros(n, np.float32)
    for q in prange(n):
        f, a, v = R / km, 1.0, 0.0
        for o in range(octaves):
            t = _vn(P[q, 0] * f + 9.1 * o, P[q, 1] * f + 3.7 * o, P[q, 2] * f - 5.3 * o, seed + o)
            v += a * ((.25 - abs(t)) * 2 if ridged else 2 * t)
            f *= 2.03
            a *= .52
        out[q] = v
    return out


def _unit(h, w):
    lo, la = np.meshgrid((np.arange(w) + .5) / w * 360 - 180, 90 - (np.arange(h) + .5) / h * 180)
    return CF.unit(lo.ravel(), la.ravel())


def _slots(age, h, w):
    s = CF._slots(age)
    a, b = s.shape
    return s[((np.arange(h) + .5) / h * a).astype(int)][:, ((np.arange(w) + .5) / w * b).astype(int)]


def _crust(age, h, w):
    """Each cell's present-day direction, and how far the plate seams are smoothed."""
    V, k = _unit(h, w), _slots(age, h, w).ravel()
    M = CF._mats(age)
    k = np.minimum(k, len(M) - 1)
    return np.einsum("nij,nj->ni", M[k], V), k


def _population():
    """The volcanoes, in the present-day frame: direction, height, radius, stretch, heading, planed."""
    rng = np.random.default_rng(1000480)
    P, A = [], []

    def ball(n):
        v = rng.normal(size=(n, 3))
        return v / np.linalg.norm(v, axis=1, keepdims=True)

    def power(n, lo, hi, b):
        u = rng.random(n)
        return (lo ** (1 - b) + u * (hi ** (1 - b) - lo ** (1 - b))) ** (1 / (1 - b))

    def add(p, h, flat, wide=1.0):
        n = len(p)
        P.append(p / np.linalg.norm(p, axis=1, keepdims=True))
        A.append(np.stack([h, (7 + h / 1000 * 11) * wide * rng.uniform(.75, 1.4, n), rng.uniform(1, 2.1, n) ** 1.0,
                           rng.uniform(0, np.pi, n), (rng.random(n) < flat).astype(float), rng.random(n)], 1))

    for c in ball(110):                                                     # provinces
        n = int(rng.integers(14, 75))
        s = rng.uniform(170, 560) / R
        q = np.cross(c, ball(1)[0]); q /= np.linalg.norm(q)
        e = np.cross(c, q)
        k = rng.uniform(1.0, 3.2)                                           # a province is long, along the crack that let it up
        d = rng.normal(size=(n, 2)) * [s * k ** .5, s / k ** .5]
        add(c + d[:, :1] * q + d[:, 1:] * e, power(n, 700, 3900, 2.1), .35)
    for c in ball(85):                                                      # hotspot trails
        t = np.cross(c, ball(1)[0]); t /= np.linalg.norm(t)
        p, L, km, turn, bend = c.copy(), rng.uniform(900, 4200), 0.0, rng.uniform(-.25, .25), rng.uniform(.2, .8)
        pts, hs, vigour = [], [], rng.uniform(.55, 1.0)
        while km < L:
            step = float(rng.gamma(2.0, 32)) + 14
            if rng.random() < .07:
                step += rng.uniform(150, 420)                                # the plume sleeps
            km += step
            turn += rng.normal(0, .10)
            if rng.random() < step / 5200:
                turn += rng.choice([-1, 1]) * bend                           # the plate changes its mind
            n = np.cross(p, t)
            t = t + n * turn * step / 1500
            p = p + t * step / R
            p /= np.linalg.norm(p); t -= p * (t @ p); t /= np.linalg.norm(t)
            n = np.cross(p, t)
            w = vigour * (1 - .45 * km / L) * (.55 + .75 * rng.random())
            pts.append(p + n * rng.normal(0, 24) / R); hs.append(np.clip(4100 * w, 500, 4300))
            for _ in range(rng.poisson(1.1)):                                # and its smaller neighbours
                pts.append(p + (n * rng.normal(0, 55) + t * rng.normal(0, 50)) / R); hs.append(rng.uniform(400, 1700))
        add(np.array(pts), np.array(hs), .3)
    add(ball(2600), power(2600, 500, 2600, 2.6), .2)                         # the scatter
    P, A = np.concatenate(P), np.concatenate(A)
    return P, A


@njit(cache=True)
def _stamp(add, pos, att, lift):
    """Lobed, stretched cones on the lat/lon grid, joined at their roots."""
    H, W = add.shape
    for n in range(len(pos)):
        px, py, pz = pos[n]
        h, r, st, az, flat, u = att[n]
        lat, lon = np.arcsin(min(max(pz, -1), 1)), np.arctan2(py, px)
        Rm = r * st * 1.35
        dy = int(Rm / (np.pi * R / H)) + 1
        cy = (np.pi / 2 - lat) / np.pi * H - .5
        cl = max(np.cos(lat), .02)
        dx = min(int(Rm / (2 * np.pi * R / W * cl)) + 1, W // 2 - 1)
        cx = (lon + np.pi) / (2 * np.pi) * W - .5
        for y in range(max(int(cy) - dy, 0), min(int(cy) + dy + 2, H)):
            la = np.pi / 2 - (y + .5) / H * np.pi
            for i in range(int(cx) - dx, int(cx) + dx + 2):
                lo = (i + .5) / W * 2 * np.pi - np.pi
                e = np.cos(la) * np.sin(lo - lon) * R
                g = (np.sin(la) * np.cos(lat) - np.cos(la) * np.sin(lat) * np.cos(lo - lon)) * R
                a = (e * np.cos(az) + g * np.sin(az)) / st
                b = -e * np.sin(az) + g * np.cos(az)
                th = np.arctan2(b, a)
                rr = np.sqrt(a * a + b * b) / (r * (1 + .20 * np.cos(2 * th + 6.28 * u) + .16 * np.cos(3 * th + 17 * u) + .08 * np.cos(5 * th + 40 * u)))
                if rr < 1.25:
                    q = max(1 - rr / 1.25, 0)
                    c = h * lift[n] * (q ** 1.55 * 1.25 + .06 * q)
                    if flat > .5:
                        c = min(c, h * lift[n] * .62)
                    o = add[y, i % W]
                    add[y, i % W] = max(o, c) + .22 * min(o, c)


def _regional(z, deep, crust, h, w, soft):
    """The basins' own depths, smooth, isotropic to the poles, their borders bent."""
    from scipy.spatial import cKDTree
    n = 26000
    i = np.arange(n) + .5
    ph, th = np.arccos(1 - 2 * i / n), np.pi * (1 + 5 ** .5) * i
    F = np.stack([np.cos(th) * np.sin(ph), np.sin(th) * np.sin(ph), np.cos(ph)], 1)
    V = _unit(256, 512)
    zs, ds = z[4::8, 4::8].ravel(), deep[4::8, 4::8].ravel()
    d, j = cKDTree(V[ds]).query(F, k=24, workers=2)
    val = np.median(zs[ds][j], axis=1)
    val[d[:, 0] > 900 / R] = np.median(zs[ds])
    P = _unit(h, w)
    wv = np.stack([soft(_fbm(crust, 2300, 11 + 9 * c, 4, False)).ravel() for c in range(3)], 1) * (620 / R)
    Q = P + wv
    Q /= np.linalg.norm(Q, axis=1, keepdims=True)
    dd, jj = cKDTree(F).query(Q, k=10, workers=2)
    ww = np.exp(-(dd * R / 210) ** 2) + 1e-9
    b = (val[jj] * ww).sum(1) / ww.sum(1)
    m = np.average(val)
    return (m + .72 * (b - m)).reshape(h, w)


def apply(Z, age):
    from scipy.ndimage import distance_transform_edt, gaussian_filter, label, zoom
    assert Z.shape == (H, W)
    lat = 90 - (np.arange(H) + .5) / H * 180
    # what stays: continents, their shelves, and islands of any size worth a name
    h, w = 512, 1024
    zc = Z.reshape(h, 4, w, 4).max(axis=(1, 3))
    hi = zc > -1400
    L, n = label(np.concatenate([hi, hi], 1))
    L = L[:, :w] if n else L
    a = np.cos(np.radians(90 - (np.arange(h) + .5) / h * 180))[:, None] * (40030 / w) * (20015 / h) * np.ones((h, w))
    LL, n = label(hi)
    for y in np.flatnonzero(hi[:, 0] & hi[:, -1]):                           # joined across the date line
        LL[LL == LL[y, -1]] = LL[y, 0]
    area = np.bincount(LL.ravel(), a.ravel(), minlength=n + 1)
    dry = np.bincount(LL.ravel(), (a * (Z.reshape(h, 4, w, 4) >= 0).mean(axis=(1, 3))).ravel(), minlength=n + 1)
    small = (area > 0) & ((area <= 45000) | ((area <= 170000) & (dry > 0) & (dry < 14000)))      # a shoal, or an islet on one
    big = hi & ~small[LL]
    V = _unit(h, w)
    from scipy.spatial import cKDTree
    d, _ = cKDTree(V[big.ravel()]).query(V, workers=2)
    off = (d * R).reshape(h, w)                                              # km from anything that stays
    k = np.clip((off - 130) / 190, 0, 1)
    k = k * k * (3 - 2 * k)
    deep_c = (off > 260) & (zc < -1800)
    if deep_c.sum() < 200:
        return Z, 0
    deep = np.repeat(np.repeat(deep_c, 4, 0), 4, 1)
    K = zoom(k, 4, order=1, mode="grid-wrap", grid_mode=True)
    gh, gw = 1024, 2048
    C, _s = _crust(age, gh, gw)
    seam = np.zeros((gh, gw), bool)                                          # across a plate seam the crust's address jumps
    seam[:, :-1] |= np.diff(_s.reshape(gh, gw), axis=1) != 0
    seam[:-1] |= np.diff(_s.reshape(gh, gw), axis=0) != 0
    seam[:, -1] |= _s.reshape(gh, gw)[:, -1] != _s.reshape(gh, gw)[:, 0]
    X = _unit(gh, gw)
    dS = (cKDTree(X[seam.ravel()]).query(X, workers=2)[0] * R).reshape(gh, gw)      # km to one

    def soft(v):
        v = v.reshape(gh, gw)
        for km, sg in ((700, 9), (330, 16)):
            t = np.clip(1 - dS / km, 0, 1)
            v = v * (1 - t) + gaussian_filter(v, sg, mode=("nearest", "wrap")) * t
        return v
    base = _regional(Z, deep, C, gh, gw, soft)
    f = lambda km, seed, o, r=False: soft(_fbm(C, km, seed, o, r))
    swell = 330 * f(1500, 71, 4) + 210 * f(620, 91, 4, True)                 # rises, and the broken backs between them
    plat = np.clip((_fbm(C, 1900, 131, 5, False).reshape(gh, gw) - .44 - .5 * np.clip(1 - dS / 420, 0, 1)) / .30, 0, 1)
    swell += 1400 * plat * plat * (3 - 2 * plat)                             # a few great lava plateaus, none cut by a seam
    plain = zoom(np.clip((off - 500) / 900, .25, 1), 2, order=1, mode="grid-wrap", grid_mode=True)      # sediment buries the near floor
    B = zoom(base + swell * plain, 2, order=1, mode="grid-wrap", grid_mode=True)
    # volcanoes
    P, A = _population()
    M = CF._mats(age)
    slot = CF._slots(age)
    pos, att = [], []
    for s in np.unique(slot):
        if s < len(M):
            q = P @ M[s]                                                    # M.T @ p, by rows
            y = np.clip(((90 - np.degrees(np.arcsin(np.clip(q[:, 2], -1, 1)))) / 180 * slot.shape[0]).astype(int), 0, slot.shape[0] - 1)
            x = ((np.degrees(np.arctan2(q[:, 1], q[:, 0])) + 180) / 360 * slot.shape[1]).astype(int) % slot.shape[1]
            m = slot[y, x] == s
            pos.append(q[m]); att.append(A[m])
    pos, att = np.concatenate(pos), np.concatenate(att)
    # the source's strung islands, each a few uneven volcanoes
    isl = 0
    for c in np.flatnonzero(small):
        m = LL == c
        if c == 0 or not m.any() or off[m].min() < 260 or Z[np.repeat(np.repeat(m, 4, 0), 4, 1)].max() < 0:
            continue
        isl += 1
        v = V[m.ravel()].mean(0); v /= np.linalg.norm(v)
        y = min(int((90 - np.degrees(np.arcsin(v[2]))) / 180 * slot.shape[0]), slot.shape[0] - 1)
        x = int((np.degrees(np.arctan2(v[1], v[0])) + 180) / 360 * slot.shape[1]) % slot.shape[1]
        home = np.round((M[min(int(slot[y, x]), len(M) - 1)] @ v) * 16).astype(int) + 32       # its crust's address, to ~400 km: the same volcanoes next keyframe
        rng = np.random.default_rng([int(t) for t in home])
        k_ = int(rng.integers(1, 5))
        q = v + rng.normal(size=(k_, 3)) * 62 / R
        q /= np.linalg.norm(q, axis=1, keepdims=True)
        pos = np.concatenate([pos, q])
        hh = rng.choice([1500, 2600, 3800, 5200, 5900], k_)
        att = np.concatenate([att, np.stack([hh, 16 + hh / 1000 * 8.5, rng.uniform(1, 2, k_), rng.uniform(0, np.pi, k_), np.zeros(k_), rng.random(k_)], 1)])
    add = np.zeros((H, W), np.float64)
    _stamp(add, pos.astype(np.float64), att.astype(np.float64), np.ones(len(pos)))
    top = B + add
    if not isl:
        top = np.minimum(top, -120 - 260 * np.exp(-np.maximum(-120 - top, 0) / 900))                     # drowned, every one: the coastline is not this file's
    else:
        y = np.maximum(top, -8000)
        near = gaussian_filter(np.repeat(np.repeat(np.isin(LL, np.flatnonzero(small)) & (LL > 0), 4, 0), 4, 1).astype(np.float32), 14, mode=("nearest", "wrap")) > .01
        top = np.where(near, np.where(y > 0, y * .45, y), np.minimum(y, -120))
    out = Z * (1 - K) + top * K
    out = np.where((K < 1) & (Z >= 0) & (out < 0) & (off.repeat(4, 0).repeat(4, 1) < 130), Z, out)
    return out.astype(np.float32), isl


def bake(age, mark, show=None):
    p = G._path(age)
    key = CF.key_name(age)
    was = S._digest(p)
    Z = S._read(p)
    out, isl = apply(Z, age)
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    im = Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB")
    if show:
        os.makedirs(show, exist_ok=True)
        v = np.clip((out + 6500) / 6500, 0, 1)
        c = np.stack([v * .5, v * .8, .3 + v * .7], -1)
        c[out >= 0] = (.5, .45, .3)
        Image.fromarray((c * 255).astype(np.uint8)).resize((2048, 1024), 1).save(os.path.join(show, "floor_%d.png" % age))
    else:
        im.save(p, "AVIF", quality=90, speed=6)
        open(os.path.join(os.path.dirname(STATE), ".old_floor_%s" % key), "w").write(S._digest(p) + " " + was)
    print("%5d Ma  land %.2f%% -> %.2f%%, %d island groups redrawn" % (age, 100 * (Z >= 0).mean(), 100 * (out >= 0).mean(), isl), flush=True)


def main():
    odd = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--ages", "--part", "--show", "--join", "--check")]
    if odd:
        sys.exit("unknown %s; write --ages A,B with a space" % odd[0])    # read as no --ages, it would do every one
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    d, moved = os.path.dirname(STATE), {}
    for f in os.listdir(d):                                                  # what parallel parts left behind
        if f.startswith(".old_floor_"):
            now, was = open(os.path.join(d, f)).read().split()
            mark[f[11:]] = now
            moved[f[11:]] = (was, now)
    if "--join" in sys.argv:
        json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
        import map_seams as MS
        MS.hand_on(moved, STATE)
        [os.remove(os.path.join(d, f)) for f in os.listdir(d) if f.startswith(".old_floor_")]
        return 0
    ages = [int(a) for a in arg("--ages", ",".join(map(str, AGES))).split(",")]
    k, n = [int(x) for x in arg("--part", "0/1").split("/")]
    show = arg("--show", None)
    todo = [a for a in ages if show or mark.get(CF.key_name(a)) != S._digest(G._path(a))]
    if "--check" in sys.argv:
        print("%d of %d keyframes to do" % (len(todo), len(ages)))
        return 1 if todo else 0
    for a in todo[k::n]:
        bake(a, mark, show)
    return 0


if __name__ == "__main__":
    sys.exit(main())
