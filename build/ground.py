"""Ground where the source elevations have none: placeholder coasts, shelves
and plains, 150-1000 Ma (3.27).

    python3 ground.py [--jobs 4] [--check] [--ages A,B]     edits the shipped fields

WHY. build/cimmeria.py (3.26) fixed one ribbon. A scan of all 251 keyframes
found the same thing elsewhere, in four kinds:

  240 Ma           every coast of Pangaea has one shelf of constant width, and
                   the margins that are shallow sea at 245 and 235 Ma are a
                   plain at +10..+60 m: northern Gondwana, Arctic Siberia,
                   western and northern Laurentia, Indochina, eastern
                   Australia. 205 and 200 Ma have a piece of it round the
                   Arctic, 180 Ma along Arabia and India.
  540-285 Ma       coasts and shelf edges drawn as smooth curves, shelves a
                   table at exactly -200 m, lowlands a table at one height.
  1000-545 Ma      cratons with rounded outlines and an even shelf.
  280-150 Ma       flat patches (shelves of Arabia and India, plains of Iran)
                   on maps that are otherwise drawn.

WHAT.
  BORROW   at 240, 205, 200 and 180 Ma the margin's ground is the neighbouring
           keyframes', carried on the model's own plates: a coast between two
           drawn ones. Real relief of the keyframe itself is kept.
  WARP     elevations are read through a displacement of some tens of km,
           fixed to the crust. Coast, shelf edge and foothill wander; nothing
           moves on average, and no sea or land is added. The shelf edge has a
           second displacement of its own, so its width varies.
  RELIEF   on ground with no detail: swells and hollows of tens of metres on
           land, banks, basins and a few low islands on the shelves.

Every bit of noise is a function of the crust's present-day position (plate
raster and rotations, like relief.crust_noise), so a bay at 480 Ma is the same
bay at 475. THE LARGE SHAPES ARE THE SOURCE'S; THE BAYS, BANKS AND ISLETS ARE
GENERATED: no published map resolves a Cambrian coast to 50 km.

Not touched: Cimmeria's window while cimmeria.py has it, the seas of
inland_seas.py (their shores are drawn), ranges above ~900 m
(their fold and thrust fields are laid on them), the open ocean, and everything
younger than 150 Ma: what is flat there is flat in the world (Tibet's plateau,
West Siberia's sea floor).
"""
import functools
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import inland_seas as S

STATE = os.path.join(S.WEB, "ground.json")
R_KM = 6371.0
GH, GW = 1024, 2048                    # the grid the noise is made on, ~20 km

# how much of the displacement each age gets
WARP = [(150, .35), (225, .4), (235, .6), (245, .6), (250, .5), (260, .5), (270, .7), (285, 1), (540, 1), (545, .9), (1000, .9)]
AGES = list(range(150, 1001, 5))
BORROW = {240: (245, 235, .5), 205: (210, 195, .5), 200: (210, 195, .1),
          180: (185, 175, .5)}      # and the first one's share

COAST = ((900, 60, 491), (420, 55, 501), (190, 28, 521), (90, 12, 541), (45, 4.5, 561))     # cell km, rms km, seed
BREAK = ((300, 46, 601), (110, 24, 621))


def _curve(c, x):
    return float(np.interp(x, [q[0] for q in c], [q[1] for q in c]))


def _smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def _g(a, s):
    from scipy.ndimage import gaussian_filter
    return gaussian_filter(a, s, mode=("nearest", "wrap"))


@functools.lru_cache(1)
def _sphere():
    lo = np.radians((np.arange(GW) + .5) / GW * 360 - 180)
    la = np.radians(90 - (np.arange(GH) + .5) / GH * 180)
    LO, LA = np.meshgrid(lo, la)
    return np.stack([np.cos(LA) * np.cos(LO), np.cos(LA) * np.sin(LO), np.sin(LA)]).astype(np.float32)


def _slot(age):
    import crust_frame as CF
    s = CF._slots(age)
    h, w = s.shape
    return s[((np.arange(GH) + .5) / GH * h).astype(int)][:, ((np.arange(GW) + .5) / GW * w).astype(int)]


class Crust:
    """The cells of `where`, per plate: index, blending weight, 0 Ma position,
    rotation. As relief.material: values are blended across a seam, never
    positions."""

    def __init__(self, age, where):
        import crust_frame as CF
        S_, V, M = _slot(age), _sphere().reshape(3, -1), CF._mats(age)
        self.frames = []
        for k in np.unique(S_[where]):
            w = _g((S_ == k).astype(np.float32), GH / 180.0)
            w = np.where(S_ == k, np.maximum(w, .5), w) * where
            i = np.flatnonzero(w > .02)
            m = M[k] if k < len(M) else np.eye(3)
            self.frames.append((i, w.ravel()[i], (m @ V[:, i]).astype(np.float64), m))

    def _sum(self, fn, n):
        acc, w2 = np.zeros((n, GH * GW)), np.zeros(GH * GW)
        for i, w, P, m in self.frames:
            acc[:, i] += w * fn(P, m)
            w2[i] += w.astype(np.float64) ** 2
        return (acc / np.sqrt(np.maximum(w2, 1e-9))).reshape(n, GH, GW).astype(np.float32)

    def noise(self, km, seed, octaves=1):
        """Zero mean, about unit rms, the same at every age."""
        import precambrian as PRE
        s = {1: .17, 2: .145}.get(octaves, .13)
        return self._sum(lambda P, m: ((PRE.fbm3(P * (R_KM / km), seed, octaves=octaves) - .5) / s)[None], 1)[0]

    def push(self, bands):
        """A displacement on the unit sphere, past frame, in radians."""
        import precambrian as PRE

        def one(P, m):
            d = np.zeros_like(P)
            for km, rms, seed in bands:
                for c in range(3):
                    d[c] += rms / R_KM / .17 * (PRE.fbm3(P * (R_KM / km), seed + 5 * c, octaves=1) - .5)
            return m.T @ d
        return self._sum(one, 3)


def _down(Z):
    from PIL import Image
    return np.asarray(Image.fromarray(np.asarray(Z, np.float32)).resize((GW, GH), Image.BOX), np.float32)


def _up(a, H, W):
    from scipy.ndimage import zoom
    if (H, W) == a.shape:
        return a
    return zoom(a, (H / GH, W / GW), order=1, mode="grid-wrap", grid_mode=True).astype(np.float32)


def _look(Z, P):
    """Z at the directions P (3, n), bilinear."""
    from scipy.ndimage import map_coordinates
    H, W = Z.shape
    n = np.sqrt((P * P).sum(0))
    x = (np.degrees(np.arctan2(P[1], P[0])) + 180) / 360 * W - .5
    y = (90 - np.degrees(np.arcsin(np.clip(P[2] / n, -1, 1)))) / 180 * H - .5
    q = np.concatenate([Z[:, -4:], Z, Z[:, :4]], 1)
    return map_coordinates(q, [np.clip(y, 0, H - 1), x + 4], order=1, mode="nearest").astype(np.float32)


def fine(z):
    """Metres of detail finer than ~150 km, on the shelf and the land."""
    s = GH / 720.0
    w = (z > -300).astype(np.float32)
    c = np.clip(z, -330, 3000)
    hp = (c - _g(c, 1.5 * s)) * w
    return np.sqrt(np.maximum(_g(hp * hp, 3 * s), 0) / np.maximum(_g(w, 3 * s), 1e-3))


def _carry(a, b, Zb):
    """Zb, the ground at age b, on the crust of age a; and where there is an answer."""
    import crust_frame as CF
    V = _sphere()
    Sa, Sb, Ma, Mb = _slot(a), _slot(b), CF._mats(a), CF._mats(b)
    P = np.zeros((3, GH, GW), np.float32)
    for k in np.unique(Sa):
        m = Sa == k
        P[:, m] = Ma[k] @ V[:, m]
    out, best = np.zeros((GH, GW), np.float32), np.full((GH, GW), 9.0, np.float32)
    sure, inner = np.zeros((GH, GW), bool), ~_seam(Sb)
    for k in np.unique(Sb):
        Q = np.einsum("ij,jkl->ikl", Mb[k].T, P)
        x = np.round((np.degrees(np.arctan2(Q[1], Q[0])) + 180) / 360 * GW - .5).astype(int) % GW
        y = np.clip(np.round((90 - np.degrees(np.arcsin(np.clip(Q[2], -1, 1)))) / 180 * GH - .5).astype(int), 0, GH - 1)
        d = np.where(Sb[y, x] == k, 1 - (Q * V).sum(0), 9.0)      # of several answers the one that moved least
        m = d < best
        out[m], best[m], sure[m] = _look(Zb, Q[:, m]), d[m], inner[y, x][m]
    # a plate's edge cells hold half of its neighbour: they, and the gaps, are
    # filled from the ground round them
    sure = (sure & (best < 0.05) & ~_seam(Sa)).astype(np.float32) + 1e-4 * (best < 0.05)
    q = _root(out)
    for s in (2.0, 5.0):
        w = _g(sure, s)
        q = np.where(sure > .5, q, _g(q * sure, s) / np.maximum(w, 1e-6))
        sure = np.where(w > .12, 1.0, sure).astype(np.float32)
    return q, _g(sure, 1.5) * (sure > .5)


def _seam(S_):
    from scipy.ndimage import maximum_filter, minimum_filter
    k = dict(size=5, mode=("nearest", "wrap"))
    return maximum_filter(S_, **k) != minimum_filter(S_, **k)


def _cimmeria(age):
    """1 inside the ribbon cimmeria.py draws, at the ages it draws it."""
    import cimmeria as C
    out = np.zeros((GH, GW), np.float32)
    if not C.active(age):
        return out
    from PIL import Image, ImageDraw
    P = np.einsum("ij,jkl->ikl", C.frame(age), _sphere())
    lon, lat = np.degrees(np.arctan2(P[1], P[0])), np.degrees(np.arcsin(np.clip(P[2], -1, 1)))
    im = Image.new("L", (1000, 500))
    ImageDraw.Draw(im).polygon([((a - 30) * 10, (55 - b) * 10) for a, b in C.WINDOW], fill=1)
    im = np.asarray(im, np.float32)
    ok = (lon > 30) & (lon < 130) & (lat > 5) & (lat < 55)
    out[ok] = im[np.clip(((55 - lat[ok]) * 10).astype(int), 0, 499), np.clip(((lon[ok] - 30) * 10).astype(int), 0, 999)]
    return np.clip(_g(out, 2.0) * 1.4, 0, 1)


def _root(z):
    return np.sign(z) * np.sqrt(np.abs(z))


def borrow(Z, age, grounds):
    """The margins of a placeholder keyframe from the drawn ones either side."""
    from scipy.ndimage import distance_transform_edt
    H, W = Z.shape
    z = _down(Z)
    b0, b1, t0 = BORROW[age]
    lat = np.degrees(np.arcsin(_sphere()[2]))
    q, w = 0.0, 0.0
    for b, t in ((b0, t0), (b1, 1 - t0)):
        g, ok = _carry(age, b, _down(grounds[b]))
        if age == 240 and b == 245:            # its Arctic shelf ends in a ruled line; 235 Ma's does not
            t = t * (1 - .8 * _smooth((lat - 40) / 10))
        k = ok * t + 1e-6
        q, w = q + k * g, w + k
    q = q / w
    g = np.sign(q) * q * q
    known = _smooth(_g((w > .2).astype(np.float32), 1.5) * 2 - 1)
    # the margin: low ground and shelf within ~900 km of deep water, and its slope
    km = 180.0 / GH * 111.2
    wide = lambda m: distance_transform_edt(np.concatenate([m, m, m], 1))[:, GW:2 * GW] * km
    c = np.maximum(np.cos(np.radians(lat)), .12)
    near = _smooth((1700 - wide(z > -1500) * (.4 + .6 * c)) / 500) * _smooth((420 - wide(z < -330) * (.4 + .6 * c)) / 150)
    own = _smooth((fine(z) - 14) / 22) * (z > 60) + _smooth((z - 160) / 200)      # relief the keyframe does have
    m = near * known * np.clip(1 - _g(np.clip(own, 0, 1), 1.0), 0, 1) * (1 - _cimmeria(age))
    if age != 240:                             # only the Arctic side at 205 and 200, only Gondwana at 180
        flat = ((fine(z) < 2.4) & (z > -30)).astype(np.float32)
        if age == 180:
            m = m * _smooth((38 - lat) / 6) * _smooth(_g(flat, 900 / km) / .04)
        else:
            m = m * _smooth((lat - 47) / 6) * _smooth(_g(flat, 420 / km) / .10)
    m = _g(m, 1.2)
    M = _up(m, H, W)
    return Z * (1 - M) + _up(g, H, W) * M, m


def _shore(Z, m):
    """Two carried coasts averaged are smoother than either, and leave specks
    where their islands do not meet. Drop the specks, and move the waterline by
    a cell or two either way (240 Ma, whose whole margin is borrowed)."""
    from scipy.ndimage import distance_transform_edt, label
    import precambrian as PRE
    H, W = Z.shape
    M = _up(m, H, W)
    lab, _n = label(Z > 0)
    speck = (lab > 0) & (np.bincount(lab.ravel())[lab] < 90) & (M > .1)
    Z = np.where(speck, -14, Z).astype(np.float32)
    d = distance_transform_edt(Z > 0) - distance_transform_edt(Z <= 0)
    i, j = np.nonzero((np.abs(d) < 5) & (M > .1) & (Z > -120) & (Z < 160))
    lo, la = np.radians((j + .5) / W * 360 - 180), np.radians(90 - (i + .5) / H * 180)
    P = np.stack([np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)])
    n = sum(w * (PRE.fbm3(P * (R_KM / km), seed, octaves=1) - .5) / .17
            for km, w, seed in ((85, 1.5, 631), (32, 1.0, 641)))
    to, z = d[i, j] + n * np.minimum(1, M[i, j] * 1.5), Z[i, j]
    Z[i, j] = np.where((to > 0) & (z <= 0), 4 + 3 * np.minimum(to, 3), np.where((to <= 0) & (z > 0), -5 + 3 * np.maximum(to, -3), z))
    return Z


def apply(Z, age, grounds=None, verbose=False):
    """The ground put into Z (metres, row 0 = north). grounds: {age: Z} of the
    keyframes BORROW names, needed at those ages only."""
    if age != int(age) or not 150 <= age <= 1000:
        return Z
    H, W = Z.shape
    Z0 = Z
    Z = np.array(Z, np.float32)
    if age in BORROW:
        if grounds is None:
            grounds = {b: S._read(_path(b)) for b in BORROW[age][:2]}
        Z, lent = borrow(Z, age, grounds)
    z = _down(Z)
    crust = z > -330
    km = 180.0 / GH * 111.2
    reach = _g((z > -1200).astype(np.float32), 160 / km) > .02
    C = Crust(age, reach)
    if age == 240:
        Z = _shore(Z, lent)
        z = _down(Z)
    free = 1 - _cimmeria(age)
    if S.active(age):                          # seas with shores of their own
        free = free * (1 - _smooth(_g(S.weight((GH, GW), age)[0], 100 / km) * 3))

    # ---- warp
    s = _curve(WARP, age)
    if s > 0:
        zs = _g(z, 1.5)
        low = 1 - .75 * _smooth((zs - 250) / 650) if age <= 540 else 1 - .35 * _smooth((zs - 400) / 800)
        shore = _smooth(_g((z > -1200).astype(np.float32), 150 / km) * 2.2 - .1)     # fades into the open ocean
        d = C.push(COAST) * (s * low * shore * free)
        outer = _smooth((-zs - 215) / 700) * shore
        d = d + C.push(BREAK) * (max(s, .5) * outer * free)
        row = np.flatnonzero(_up((np.abs(d).sum(0) > 1e-6).astype(np.float32), H, W).ravel() > 0)
        lo = np.radians((np.arange(W) + .5) / W * 360 - 180)
        la = np.radians(90 - (np.arange(H) + .5) / H * 180)
        a, b = lo[row % W], la[row // W]
        P = np.stack([np.cos(b) * np.cos(a), np.cos(b) * np.sin(a), np.sin(b)])
        for c in range(3):
            P[c] += _up(d[c], H, W).ravel()[row]
        Zw = Z.copy().ravel()
        Zw[row] = _look(Z, P)
        Z = Zw.reshape(H, W)
        z = _down(Z)

    # ---- relief where there is none
    f = fine(z)
    plain = _g((1 - _smooth((f - 1.5) / 7.0)) * (z > -330), 1.0) * free
    if age < 285:                              # these maps are drawn: only their flat patches
        plain = _g((1 - _smooth((f - 2) / 4.5)) * (z > -330) * (z < 400), 1.5) * free
        if age >= 250 or age in (245, 240, 235, 230):
            plain = np.maximum(plain, .5 * (np.abs(z + 5) < 6) * free)
    broad, mid = C.noise(430, 701), C.noise(170, 711)
    small, tiny = C.noise(75, 721), C.noise(36, 731)
    from scipy.ndimage import distance_transform_edt
    inland = _smooth(_g((z > 0).astype(np.float32), 45 / km) * 2 - 1)
    hill = 20 * broad + 17 * mid + 11 * small + 7 * tiny
    hill = hill * np.clip(.7 + np.maximum(z, 0) / 250.0, .7, 1.7)
    up = np.maximum(z + hill, 5 + .25 * np.maximum(z, 0) + 3 * (tiny + 1.2) * (tiny > -1.2))
    land = np.where(z > 0, inland * up + (1 - inland) * np.maximum(z + .5 * hill, 2), z)
    n = (.95 * mid + .65 * broad + .5 * small + .3 * tiny) / 1.29
    D = np.maximum(-z, 0)
    floor = np.maximum(D, 25 + 22 * np.clip(-n, 0, 2))            # a shelf at -3 m gets some depth
    bank = floor * (1 - .86 * _smooth((n - .25) / 1.9)) + 26 * np.clip(-n - .4, 0, 1.6)
    isle = 60 * np.clip(n + .35 * (broad - 1.6) + .12 * tiny - 1.75, 0, 1) - 6   # in groups, on the broad swells
    sea = np.where(isle > 0, isle, -np.maximum(bank, 4))
    edge = _smooth(_g((z < -330).astype(np.float32), 30 / km) * 3)          # none on the slope
    shallow = _smooth(_g((z < 0).astype(np.float32), 25 / km) * 2 - .7)      # nor against the beach
    r = (np.where(z > 0, land, z + (sea - z) * shallow * (1 - edge)) - z) * plain * (z > -330)
    r = _drain(z, z + r) - z
    Z = Z + _up(r.astype(np.float32), H, W)
    if age == 240:
        from scipy.ndimage import label
        lab, _n = label(Z > 0)
        Z = np.where((lab > 0) & (np.bincount(lab.ravel())[lab] < 12) & (_up(lent, H, W) > .1), -8, Z).astype(np.float32)
    if verbose:
        a = np.cos(np.radians(90 - (np.arange(H) + .5) / H * 180))[:, None]
        sh = lambda q: float((a * q).sum() / (a.sum() * W) * 100)
        print("  %4d Ma: land %.1f%% -> %.1f%%, became sea %.2f, became land %.2f, flat shelf and plain %.1f%% -> %.1f%%"
              % (age, sh(Z0 > 0), sh(Z > 0), sh((Z0 > 0) & (Z <= 0)), sh((Z0 <= 0) & (Z > 0)),
                 sh(_up(((fine(_down(Z0)) < 2.2) & (_down(Z0) > -300)).astype(np.float32), H, W)),
                 sh(_up(((fine(_down(Z)) < 2.2) & (_down(Z) > -300)).astype(np.float32), H, W))), flush=True)
    return Z


def _drain(z, new):
    """new, with the hollows it has and z has not filled to within 3 m of their
    outlets: the lake bake would put a lake in every one of them."""
    import bake_lakes as BL
    dry = (z > 0) & (new > 0)
    pit = lambda q: (lambda a: (BL.fill_depressions(a) - a, a))(np.where(dry, q, -50.0).astype(np.float32))
    was, _ = pit(z)
    now, a = pit(new)
    more = np.maximum(now - was, 0)
    return np.where(dry, a + more - 3 * np.tanh(more / 3), new).astype(np.float32)


def _path(age):
    import crust_frame as CF
    return os.path.join(S.WEB, "fields", CF.key_name(age) + "_e.avif")


def _one(age):
    from PIL import Image
    p = _path(age)
    if age in BORROW:                          # land and sea change places: the rain has to follow
        return S._flood_one(age, apply)
    out = apply(S._read(p), age, verbose=True)
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    Image.fromarray((np.clip(e, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)
    return age, S._digest(p), None, 0.0, 0.0


def _hand_on(key, was, now):
    """The seas and Cimmeria mark the _e they wrote. Where that is the file this
    step just changed, move their mark along, or they would run again on top."""
    for name in ("inland_seas.json", "cimmeria.json"):
        p = os.path.join(S.WEB, name)
        m = json.load(open(p)) if os.path.exists(p) else {}
        if was and m.get(key) == was:
            m[key] = now
            json.dump(m, open(p, "w"), indent=0, sort_keys=True)


def main():
    """The shipped _e (and _r where BORROW moved a coast), once each: run it
    last, after relief is in. BORROW's ages go first, while their neighbours are
    as the source drew them. Then rederive_fields.py --ages ..., labels, sheets."""
    from concurrent.futures import ProcessPoolExecutor
    import crust_frame as CF
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    want = [int(a) for a in arg("--ages", ",".join(map(str, AGES))).split(",")]
    todo = [a for a in want if mark.get(CF.key_name(a)) != S._digest(_path(a))]
    print("%d keyframes to do, %d done" % (len(todo), len(want) - len(todo)), flush=True)
    if "--check" in sys.argv:
        return 1 if todo else 0
    was = {a: S._digest(_path(a)) for a in todo}
    softp = os.path.join(S.WEB, "rain_soft.json")
    soft = json.load(open(softp)) if os.path.exists(softp) else {}
    with ProcessPoolExecutor(int(arg("--jobs", 4))) as ex:
        for part in ([a for a in todo if a in BORROW], [a for a in todo if a not in BORROW]):
            for a, e, r, _lo, _hi in ex.map(_one, part):
                mark[CF.key_name(a)] = e
                _hand_on(CF.key_name(a), was[a], e)
                if r:
                    soft[CF.key_name(a) + "_r.webp"] = r
                    json.dump(soft, open(softp, "w"), indent=0, sort_keys=True)
                json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
    print("next: python3 rederive_fields.py --ages " + ",".join(map(str, todo)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
