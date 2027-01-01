"""Rain moved toward where salt and coal were really laid down (3.45).

    python record_rain.py [--check] [--test] [age ...]

The climate solve puts its dry belts by latitude, wind and mountains. Against 1,893 dated gypsum and salt beds and 5,354
coals of the last 410 Myr (Cao et al. 2018, after Boucot et al. 2013) it is good for coal and poor for old salt: before
300 Ma only one salt bed in eight lay on dry ground. Here every bed says what its place was: salt wants rain well under
what the air can take up, coal wants plenty. Where the map already agrees a bed says "leave it", so the average of the
beds round a place is a fair one. The change is a factor on the rain, worked out as a logarithm in two passes: 1,500 km
wide at half strength, then 480 km wide on what is left. Beds count fully in their own stage and fade over 14 Myr either
side, so no desert blinks. Under 35 Ma the measured rain of today takes over (rain_anchor.py).

The table is not ours to pass on (rock_map.recorded_salt): it is read from build/cache/rocks, and the script stops
without it. Each `_r` is changed once; record_rain.json keeps the digest of what was written. Runs after warm_rain.py.
Then river_field.py and rock_map.py for the ages it names.
"""
import json, os, sys
import numpy as np
from PIL import Image
from scipy.spatial import cKDTree
import belt_memory as B
import rain_fill as RFILL
import rain_soften as RS
import rock_map as M

MARK = os.path.join(B.HERE, "record_rain.json"); SALT, COAL = .16, .46       # rain over need: shrubs give way to bare ground at .26
AGES = [a for a in range(10, 436, 5)]

def table():
    """kind (0 salt, 1 coal), unit vector on today's crust, from, to."""
    out = []
    for kind, k in enumerate(("Evaporites", "Coals")):
        b = open(os.path.join(B.HERE, "cache", "rocks", "PresentDay_%s_Matthews2016_410-0Ma.dbf" % k), "rb").read()
        n, h, w = (int.from_bytes(b[i:j], "little") for i, j in ((4, 8), (8, 10), (10, 12))); f = {}; o = 32; q = 1
        while b[o] != 13: f[b[o:o + 11].split(b"\0")[0].decode()] = (q, q + b[o + 16]); q += b[o + 16]; o += 32
        for i in range(n):
            g = lambda c: float(b[h + i * w + f[c][0]:h + i * w + f[c][1]])
            out.append((kind, *M.unit(g("ModernLONG"), g("ModernLAT")), g("FROMAGE"), g("TOAGE")))
    return np.array(out)

_t = None
def places(a, pick=None):
    """The beds that speak at age a: kind, cell, weight."""
    global _t
    if _t is None: _t = table()
    t = _t if pick is None else _t[pick]
    w = 1 - M.ss(0, 14, np.maximum(a - t[:, 4], t[:, 5] - a)); t, w = t[w > .01], w[w > .01]
    S = M.state(a); m = np.einsum("hwij,hwj->hwi", S["A"][S["s"]], B.P0).reshape(-1, 3); ok = np.flatnonzero((S["s"].ravel() >= 0) & (S["z"].ravel() > -250))
    if not len(t): return np.zeros(0, int), np.zeros(0, int), np.zeros(0)
    d, i = cKDTree(m[ok]).query(t[:, 1:4]); near = d * M.R < 220
    return t[near, 0].astype(int), ok[i[near]], w[near]

P = M.unit(np.repeat(((np.arange(M.W) + .5) / M.W * 360 - 180)[None], M.H, 0), M.LAT)
def ratio(S): return np.log(np.maximum(S["r"], .012) / (.46 * np.clip((S["T"] + 12) / 34, .16, 1.35)))

def change(a, pick=None):
    """The logarithm of the factor on the rain, on rock_map's grid."""
    S = M.state(a); L = M.G(ratio(S), 1.0); kind, c, w = places(a, pick); C = np.zeros((M.H, M.W))
    if not len(c): return C
    # many beds of one basin are one witness: a bed's weight falls with its company inside 200 km
    p = P.reshape(-1, 3)[c]; T = cKDTree(p); w = w / np.array([np.sqrt(len(x)) for x in T.query_ball_point(p, 200 / M.R)])
    for width, k, floor in ((1500, .5, 1.2), (480, 1., .22)):
        l = (L + C).ravel()[c]; e = np.where(kind == 0, np.minimum(np.log(SALT) - l, 0), np.maximum(np.log(COAL) - l, 0))
        s = np.zeros(M.H * M.W); n = s.copy(); q = P.reshape(-1, 3)
        for i in range(0, len(c), 200):
            g = np.exp(-np.maximum(2 - 2 * (q @ p[i:i + 200].T), 0) * M.R ** 2 / (2 * (width / 1.6) ** 2)) * w[i:i + 200]; s += g @ e[i:i + 200]; n += g.sum(1)
        C = C + k * (s / (n + floor)).reshape(M.H, M.W)
    return np.clip(C, -2.3, 2.0) * M.ss(5, 35, a) 

def after(S, C): return np.maximum(S["r"], .009 * (C > .05)) * np.exp(C)
def dryness(S, r): return 1 - M.ss(.10, .42, r / (.46 * np.clip((S["T"] + 12) / 34, .16, 1.35)))

def apply(a):
    p = os.path.join(M.FLD, M.nm(a) + "_r.webp"); r = np.asarray(Image.open(p).convert("RGB"))[..., 0] / 255.
    e = Image.open(p.replace("_r.webp", "_e.avif")).convert("RGB").getchannel(0)
    land = np.asarray(e.resize((r.shape[1], r.shape[0]), Image.BILINEAR)) >= 128
    C = np.asarray(Image.fromarray(change(a).astype("f4")).resize((r.shape[1], r.shape[0]), Image.BICUBIC))
    out = RFILL.apply(np.clip(np.where(land, np.maximum(r, .009 * (C > .05)) * np.exp(C), r), 0, 1), land)
    Image.fromarray((np.clip(out, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "WEBP", quality=90, method=6)
    return RS._digest(p)

def test(a):
    """Beds kept out of the fit: a fifth of the sites (by place, so that neighbours leave together)."""
    global _t
    if _t is None: _t = table()
    S = M.state(a); cell = np.floor(_t[:, 1:4] * 12).astype(int) @ np.array([7, 131, 1709]); out = []
    w = M.COS * (S["z"] > 0)
    for f in range(5):
        hold = (cell * 2654435761 % 2 ** 32 >> 7) % 5 == f; C = change(a, ~hold); kind, c, ww = places(a, hold); k = ww > .99
        d0, d1 = S["dry"].ravel()[c], dryness(S, after(S, C)).ravel()[c]; out.append(np.stack([np.full(k.sum(), a), kind[k], d0[k], d1[k]], 1))
    C = change(a); kind, c, ww = places(a); k = ww > .99; D = dryness(S, after(S, C)); own = np.stack([np.full(k.sum(), a), kind[k], S["dry"].ravel()[c][k], D.ravel()[c][k]], 1)
    M._s.clear(); B._c.clear()
    return np.concatenate(out), own, (a, (S["dry"] * w).sum() / w.sum(), (D * w).sum() / w.sum())

def main():
    from concurrent.futures import ProcessPoolExecutor
    ages = [int(x) for x in sys.argv[1:] if x[0] != "-"] or AGES; mark = json.load(open(MARK)) if os.path.exists(MARK) else {}
    if "--test" in sys.argv:
        with ProcessPoolExecutor(4) as ex: R = list(ex.map(test, ages))
        h = np.concatenate([r[0] for r in R]); o = np.concatenate([r[1] for r in R])
        for n, q in (("kept out", h), ("used", o)):
            for lo, hi in ((10, 66), (66, 145), (145, 252), (252, 300), (300, 420)):
                s = q[(q[:, 0] >= lo) & (q[:, 0] < hi)]; f = lambda k, j: (s[s[:, 1] == k][:, j] > .5).mean() if (s[:, 1] == k).any() else -1
                print("%-8s %3d-%3d  salt on dry ground %.2f -> %.2f   coal on dry %.2f -> %.2f   (%d, %d)" % (n, lo, hi, f(0, 2), f(0, 3), f(1, 2), f(1, 3), (s[:, 1] == 0).sum(), (s[:, 1] == 1).sum()))
        for r in R[::8]: print("%4d Ma  dry share of land %.2f -> %.2f" % r[2])
        return
    todo = [a for a in dict.fromkeys(ages) if mark.get(M.nm(a)) != RS._digest(os.path.join(M.FLD, M.nm(a) + "_r.webp"))]
    if "--check" in sys.argv: print("%d due: %s" % (len(todo), todo)); return
    with ProcessPoolExecutor(4) as ex:
        for a, d in zip(todo, ex.map(apply, todo)): 
            mark[M.nm(a)] = d; json.dump(mark, open(MARK, "w"), indent=0, sort_keys=True); print(a, end=" ", flush=True)      # after each age: an interrupted run must not correct an age twice
    for path in (RS.MARK, os.path.join(B.HERE, "warm_rain.json")):           # the passes before this one leave these files be
        j = json.load(open(path)) if os.path.exists(path) else {}; j.update({M.nm(a) + ("_r.webp" if path == RS.MARK else ""): mark[M.nm(a)] for a in ages if M.nm(a) in mark}); json.dump(j, open(path, "w"), indent=0, sort_keys=True)

if __name__ == "__main__": main()
