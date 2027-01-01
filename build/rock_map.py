#!/usr/bin/env python3
"""WHAT THE GROUND IS MADE OF (3.44). README 5.40.

    python rock_map.py [--part k/n] [ages ...]        # web/fields/*_g.webp

Until 3.44 the shader chose rock by a noise fixed to the crust: a basalt plain or
a red basin lay where the dice fell, at every age. Here the ground is laid down
and worn away as the model tells it. Every cell of an age is carried back on its
plate through the older keyframes, and at each stop it either gains a bed or
loses one:

    warm shallow sea        limestone, cream
    cold or muddy sea       shale and sand, no colour of its own
    low, dry, warm land     red beds
    low, wet land           river mud, no colour of its own
    flood basalt erupting   a thick pile of lava (hotspots.json, 62 provinces)
    behind a trench         lava and ash
    high ground             worn down, faster the higher it stands

What is left on top at the end is what the age shows. Rock that has lost
everything shows its old floor: the shield. So the Deccan is black because the
Deccan erupted there, and it was never black before 66 Ma.

The file, 1024 x 768 RGBA, lossless:

    rows 0-511, 1024 wide     R lava   G limestone   B red beds   A sand (24 + 231 x)
    rows 512-767, columns 0-511
                              R salt   G live volcanoes   B how the wind is turned
                              from its zone's own line (128 none, +-90 degrees)
                              A how near a rift is (24 + 231 x, 0 at 450 km)

Sand is made here too, because it is a matter of wind and ground: loose sand is
taken from dry low floors, carried down the wind that bends round high ground,
and dropped where the ground rises or the air slows.

THE LARGE SHAPES FOLLOW THE MODEL; no one has mapped the surface rock of a
vanished land, and MODEL-GAPS says so. Two records are laid over it: the mapped
rock of today, fading with age, and the salt beds dated to each age. Reads what is shipped. About 3 s an age.
"""
import json, os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from scipy.spatial import cKDTree
import belt_memory as B
import ice_field as I
from climate import climate_at

W, H = B.W, B.H; W2, H2 = 1024, 512; FLD = B.FLD; nm = B.nm; R = 6371.
G = lambda x, k: gaussian_filter(x, k, mode=("nearest", "wrap"))
ss = I.ss
lat = 90 - (np.arange(H) + .5) / H * 180
LAT = np.repeat(lat[:, None], W, 1); COS = np.cos(np.radians(LAT))

# How far a province's lava reached when it was fresh, km, rounded from published areas; the rest 260.
REACH = {'Columbia River Basalts': 260, 'Ethiopian Traps': 430, 'Yemen Traps': 210, 'Sierra Madre Occidental': 330, 'North Atlantic Igneous': 650, 'Deccan Traps': 480, 'Madagascar Traps': 420,
         'High Arctic (HALIP)': 600, 'Rajmahal Traps': 200, 'Parana-Etendeka': 640, 'Karoo': 620, 'Chon Aike': 420, 'Central Atlantic (CAMP)': 900, 'Siberian Traps': 980, 'Emeishan Traps': 340,
         'Panjal Traps': 170, 'Tarim LIP': 330, 'Kalkarindji': 520, 'Franklin LIP': 650, 'Ferrar': 420, 'Willouran / Gairdner': 480, 'Yakutsk-Vilyui Traps': 320, 'Central Iapetus': 480, 'Whitsunday': 380, 'Kola-Dnieper': 380}
THIN = {'Siberian Traps': 1.7, 'Emeishan Traps': 1.2, 'Karoo': .7, 'Central Atlantic (CAMP)': .45, 'Sierra Madre Occidental': .5, 'Chon Aike': .4, 'Whitsunday': .4, 'Malani Igneous Suite': .4}

def unit(lo, la):
    lo, la = np.radians(lo), np.radians(la); return np.stack([np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)], -1)

def _address(h):                                 # where on today's crust a province lies
    tr = h.get("tr")
    if tr and tr[0][0] == 0: return unit(tr[0][1], tr[0][2])
    a = int(round(h["peak"] / 5) * 5); lo, la = (tr[0][1:] if tr else (h["lon"], h["lat"]))
    if tr: a = int(tr[0][0])
    s, _, _, _, A = B.frame(a); y = min(H - 1, int((90 - la) / 180 * H)); x = int((lo + 180) / 360 * W) % W
    return A[s[y, x]] @ unit(lo, la)

HOT = json.load(open(os.path.join(B.WEB, "hotspots.json"))); _lips = None
def lips():
    global _lips
    if _lips is None: _lips = [(h["n"], h["peak"], _address(h), REACH.get(h["n"], 260), THIN.get(h["n"], 1.)) for h in HOT if h["k"] == "lip"]
    return _lips

_s = {}
def state(a):
    """The stop at age a: height, dryness 0..1, warmth, arc, the gain and loss of a 5 Myr step there."""
    if a not in _s:
        s, z, _, _, A = B.frame(a)
        r = np.asarray(Image.open(os.path.join(FLD, nm(a) + "_r.webp")).convert("L").resize((W, H), Image.BOX), "f4") / 255 * 1.3      # the shader's RF_MAX
        T = I.t_sea_level(LAT, climate_at(a)["temp"]) - np.maximum(z, 0) * .0058
        dry = 1 - ss(.10, .42, r / (.46 * np.clip((T + 12) / 34, .16, 1.35)))
        arc = 1 - np.asarray(Image.open(os.path.join(FLD, nm(a) + "_t.webp")).convert("RGBA").resize((W, H)), "f4")[..., 3] / 255
        up = np.maximum(z, 0); hi = G(np.maximum(up - 500, 0), 3); mean = G(z, 5); rough = np.sqrt(np.maximum(G(z * z, 1.6) - G(z, 1.6) ** 2, 0))
        sea = ss(0, -40, z) * ss(-1500, -500, z); low = ss(0, 20, z) * ss(900, 300, z) * ss(260, 90, rough)
        lime = sea * ss(13, 19, T) * ss(420, 120, hi); red = low * dry * ss(4, 14, T)
        gain = .11 * sea + .05 * low + .16 * arc * ss(0, 30, z)
        loss = .008 + .055 * (up / 1000) ** 1.3
        _s[a] = dict(s=s, z=z, r=r, A=A, dry=dry, T=T, arc=arc * ss(0, 30, z), sea=sea, low=low, lime=lime, red=red, gain=gain, loss=loss, mean=mean, rough=rough)
    return _s[a]

def history(a):
    """What lies on top: shares of lava, limestone, red beds. What is left over is shield, shale and river mud."""
    S = state(a); t = S["s"].copy(); m = np.einsum("hwij,hwj->hwi", S["A"][S["s"]], B.P0)
    wob = .66 + .68 * B.vn(m * 14 + 40, 901) + .44 * (B.vn(m * 37 + 40, 907) - .5)
    V = np.ones((H, W)); gone = np.zeros((H, W)); out = np.zeros((3, H, W)); b = a; pend = [L for L in lips() if L[1] >= a - 2.5]
    while b <= 1000 and b < a + 720:
        dt = b - a; step = 5 if dt < 80 else 10 if dt < 200 else 20
        if dt % step == 0 or b == 1000:
            Q = state(b); q = np.einsum("hwji,hwj->hwi", Q["A"][t.clip(0)], m)
            y = ((.5 - np.arcsin(q[..., 2].clip(-1, 1)) / np.pi) * H).astype(int).clip(0, H - 1); x = ((np.arctan2(q[..., 1], q[..., 0]) / (2 * np.pi) + .5) * W).astype(int) % W
            ok = (t >= 0) & (Q["s"][y, x] == t); k = step / 5 * (20 if b == 1000 else 1)      # before the oldest map its own state is taken to have lasted 100 Myr
            erupt = np.zeros((H, W))
            for L in list(pend):
                if b - step / 2 <= L[1] < b + step / 2:
                    pend.remove(L); d = R * np.arccos((m @ L[2]).clip(-1, 1)); erupt = np.maximum(erupt, L[4] * ss(1.28, .66, d / L[3] / wob))
            z = Q["z"][y, x]; erupt = erupt * ss(-300, 0, z)
            for d, c in ((5. * erupt, (1, 0, 0)), (k * np.where(ok, Q["gain"][y, x], 0), None)):       # newest first: the lava lies on that stop's beds
                left = np.maximum(d - gone, 0); gone = np.maximum(gone - d, 0); w = V * (1 - np.exp(-left / .16)); V = V - w
                if c: out[0] += w
                else:
                    g = np.maximum(Q["gain"][y, x], 1e-6)
                    out[0] += w * .16 * Q["arc"][y, x] / g * .55; out[1] += w * .055 * Q["lime"][y, x] / g; out[2] += w * .05 * Q["red"][y, x] / g
            gone = gone + k * np.where(ok, Q["loss"][y, x], 0)
        t = np.where(t >= 0, B.OLD[b][t.clip(0)], -1) if b in B.OLD else t; b += 5
    return out, m, V

def wind(a):
    """The zone's wind line, bent round high ground: unit east and north parts, and the turn in radians."""
    S = state(a); wl = np.radians(45) * np.clip(LAT / 6, -1, 1); sgn = np.where(np.abs(LAT) < 31, -1., 1.)      # trades blow toward the equator and the west
    u, v = np.cos(wl) * sgn, np.sin(wl) * sgn
    up = G(np.maximum(S["z"], 0), 2.2); ex = (np.roll(up, -1, 1) - np.roll(up, 1, 1)) / (2 * 78e3 * np.maximum(COS, .1)); ny = -np.gradient(up, axis=0) / 78e3
    sl = np.hypot(ex, ny); k = ss(.0012, .0055, sl); ex, ny = ex / np.maximum(sl, 1e-9), ny / np.maximum(sl, 1e-9); into = u * ex + v * ny
    u2, v2 = u - k * into * ex, v - k * into * ny; u2, v2 = G(u2, 2.4), G(v2, 2.4); n = np.maximum(np.hypot(u2, v2), 1e-6); u2, v2 = u2 / n, v2 / n
    turn = np.arctan2(u * v2 - v * u2, u * u2 + v * v2); return u2, v2, np.clip(np.where(np.abs(turn) > np.pi / 2, turn - np.sign(turn) * np.pi, turn), -np.pi / 2, np.pi / 2)

def sand(a, S, u, v):
    """Loose sand taken from dry low floors, carried down the wind, dropped where the ground rises."""
    land = ss(0, 25, S["z"]); dry = ss(.55, .95, S["dry"]) * land * ss(-6, 2, S["T"])
    low = S["mean"] - S["z"]; src = dry * ss(-60, 160, low) * ss(240, 60, S["rough"]) * ss(1700, 900, S["z"]); q = np.zeros((H, W)); dep = q.copy()
    yy, xx = np.mgrid[0:H, 0:W].astype("f4"); hx = .55 * u / np.maximum(COS, .12); hy = -.55 * v
    zz = G(np.maximum(S["z"], 0), 1.2); rise = np.maximum(u * (np.roll(zz, -1, 1) - np.roll(zz, 1, 1)) / (156 * np.maximum(COS, .1)) - v * np.gradient(zz, axis=0) / 78, 0)     # m per km
    hold = np.clip(.030 + .055 * ss(.2, 2.5, rise) + .06 * ss(-40, 200, low), 0, .3) + 1.0 * (1 - dry)       # out of the dry belt it is lost
    for _ in range(46):
        q = map_coordinates(np.pad(q, ((0, 0), (8, 8)), mode="wrap"), [(yy - hy).clip(0, H - 1), xx - hx + 8], order=1, mode="nearest") if np.abs(hx).max() < 7.9 else q
        q += src * .1; d = q * np.minimum(hold, 1); q -= d
    dep = q * hold * dry * ss(300, 90, S["rough"]) * ss(1900, 1100, S["z"]); return G(dep, .7)

_ev = None
def recorded_salt(a, S, m):
    """Where gypsum or salt of this age has been found (Cao et al. 2018, after Boucot et al. 2013), 0..1.

    The table is not ours to pass on, so it is read from build/cache/rocks: www.earthbyte.org/webdav/ftp/Data_Collections/
    Cao_etal_2018_GM.zip, PresentDay_Evaporites_Matthews2016_410-0Ma.dbf. Without it the bake stops, so that nobody
    loses these beds unawares; NOSALT=1 goes on without them."""
    global _ev
    if _ev is None:
        _ev = np.zeros((0, 5)); p = os.path.join(B.HERE, "cache", "rocks", "PresentDay_Evaporites_Matthews2016_410-0Ma.dbf")
        if not os.environ.get("NOSALT"):
            b = open(p, "rb").read(); n, h, w = (int.from_bytes(b[i:j], "little") for i, j in ((4, 8), (8, 10), (10, 12))); f = {}; o = 32; q = 1
            while b[o] != 13: f[b[o:o + 11].split(b"\0")[0].decode()] = (q, q + b[o + 16]); q += b[o + 16]; o += 32
            get = lambda i, k: float(b[h + i * w + f[k][0]:h + i * w + f[k][1]])
            rows = [(get(i, "ModernLONG"), get(i, "ModernLAT"), get(i, "FROMAGE"), get(i, "TOAGE")) for i in range(n)]; v = np.array([r for r in rows if r[2] > 5]); _ev = np.concatenate([unit(v[:, 0], v[:, 1]), v[:, 2:]], 1)
    e = _ev[(_ev[:, 3] >= a - 1) & (_ev[:, 4] <= a + 1)]
    if a < 5 or not len(e): return np.zeros((H, W))
    d = cKDTree(e[:, :3]).query(m.reshape(-1, 3))[0].reshape(H, W) * R; return np.exp(-(d / 170) ** 2) * (S["s"] >= 0)

_gl = None
def today(a, g, m):
    """The mapped rock of today (GLiM at half a degree, Hartmann & Moosdorf 2012, doi 10.1594/PANGAEA.788537, CC BY 3.0), laid over the
    rule's and riding the crust. It fades with age, a third left at 40 Myr, since the top bed then was another one. Reads build/cache/rocks:
    epic.awi.de/id/eprint/31092/1/hartmann-moosdorf_2012.zip. Under ice and water the rule stands. Also returns the mapped salt."""
    global _gl
    if _gl is None:
        L = np.loadtxt(os.path.join(B.HERE, "cache", "rocks", "glim_wgs84_0point5deg.txt.asc"), skiprows=6); at = lambda d: np.select([L == k for k in d], list(d.values()), 0.)
        known = ((L > 0) & ~np.isin(L, (11, 15, 16))).astype(float)      # 1 su 2 vb 3 ss 4 pb 5 sm 6 sc 7 va 8 mt 9 pa 10 vi 11 water 12 py 13 pi 14 ev 15 no data 16 ice
        blur = lambda c: gaussian_filter(c * known, .75, mode=("nearest", "wrap")); _gl = [blur(x) for x in (known, at({2: 1., 10: .7, 7: .45, 12: .35}), at({6: 1., 5: .28}), at({1: .8, 3: 1., 5: .8, 14: .8}), at({14: 1.}))]
    w = np.exp(-abs(a) / 40.)
    if w < .02: return g, 0.
    y = (.5 - np.arcsin(m[..., 2].clip(-1, 1)) / np.pi) * 360 - .5; x = (np.arctan2(m[..., 1], m[..., 0]) / (2 * np.pi) + .5) * 720 - .5
    f = [map_coordinates(np.pad(c, ((0, 0), (2, 2)), mode="wrap"), [y, x + 2], order=1, mode="nearest") for c in _gl]; k = f[0] * w * (state(a)["s"] >= 0)
    n = np.maximum(f[0], 1e-3); lava, lime, sed, ev = (c / n for c in f[1:])
    return np.stack([g[0] * (1 - k) + k * lava, g[1] * (1 - k) + k * lime, g[2] * (1 - k * (1 - sed))]), k * ev

_pl = None
def rift(a, S):
    global _pl
    if _pl is None: _pl = json.load(open(os.path.join(B.WEB, "plates_time.json")))
    pts = []
    for b in _pl[str(a)]["b"]:
        if b["c"] != "ridge": continue
        p = np.array(b["p"], float)[:, :2]; e = unit(p[:, 0], p[:, 1])
        for i in range(len(e) - 1):
            n = max(2, int(np.linalg.norm(e[i + 1] - e[i]) * R / 25)); f = np.linspace(0, 1, n)[:, None]; pts.append(e[i] * (1 - f) + e[i + 1] * f)
    if not pts: return np.zeros((H, W))
    d = cKDTree(np.concatenate(pts)).query(B.P0.reshape(-1, 3))[0].reshape(H, W) * R; return np.clip(1 - d / 450, 0, 1)

def live(a, S, m, rf):
    """Where volcanoes stand today or stood a few million years ago."""
    land = ss(-50, 20, S["z"]); v = ss(.10, .55, G(S["arc"], 1.0)) * .9
    for h in HOT:
        if h["k"] == "plume" and h["e0"] <= a <= h["e1"]: v = np.maximum(v, np.exp(-(R * np.arccos((B.P0 @ unit(h["lon"], h["lat"])).clip(-1, 1)) / 230) ** 2))
    for n, pk, p, reach, _ in lips():
        if -3 < pk - a < 14: v = np.maximum(v, .6 * ss(14, 1, pk - a) * ss(1.0, .5, R * np.arccos((m @ p).clip(-1, 1)) / reach))
    return np.maximum(v, .62 * ss(.55, .95, rf)) * land

def bake(a, out):
    S = state(a); g, m, V = history(a); g, ev = today(a, np.stack([G(x, .55) for x in g]), m); u, v, turn = wind(a); rf = rift(a, S); vo = live(a, S, m, rf); sd = sand(a, S, u, v)
    low = S["mean"] - S["z"]; salt = ss(.75, 1., S["dry"]) * ss(60, 330, low) * ss(170, 50, S["rough"]) * ss(0, 5, np.abs(S["z"])) * ss(-50, 5, S["z"]) * ss(2, 12, S["T"])
    salt = np.maximum.reduce([salt, recorded_salt(a, S, m) * ss(.12, .5, S["dry"]) * ss(320, 110, S["rough"]) * ss(-60, 5, S["z"]) * ss(1600, 700, S["z"]) * ss(0, 8, S["T"]), ev * ss(.3, .8, S["dry"]) * ss(320, 110, S["rough"])])      # found in the rock itself
    big = lambda x, o=1: map_coordinates(np.pad(x, ((0, 0), (4, 4)), mode="wrap"), np.meshgrid((np.arange(H2) + .5) / 2 - .5, (np.arange(W2) + .5) / 2 - .5 + 4, indexing="ij"), order=o, mode="nearest")
    keep = G(ss(-150, 0, S["z"]), 1.5) > .02
    top = np.stack([big(x * keep) for x in g] + [big(np.clip(sd / SAND, 0, 1) * keep)], -1)
    top = np.round(top.clip(0, 1) * 31) / 31; im = np.zeros((768, 1024, 4), "u1"); im[..., 3] = 24
    im[:512, :, :3] = np.round(top[..., :3] * 255); im[:512, :, 3] = 24 + np.round(top[..., 3] * 231)
    k3 = keep.astype("f4"); im[512:, :512, 0] = np.round(np.round(salt * k3 * 31) / 31 * 255); im[512:, :512, 1] = np.round(np.round(vo * k3 * 31) / 31 * 255)
    im[512:, :512, 2] = 128 + np.round(turn * k3 / (np.pi / 2) * 30) * 4; im[512:, :512, 3] = 24 + np.round(np.round(rf * k3 * 77) * 3)
    p = os.path.join(out, nm(a) + "_g.webp"); Image.fromarray(im, "RGBA").save(p, "WEBP", lossless=True, method=4, exact=True); return p
SAND = .042

def main():
    v = sys.argv[1:]; k, n = 0, 1
    if "--part" in v: i = v.index("--part"); k, n = map(int, v[i + 1].split("/")); del v[i:i + 2]
    out = os.environ.get("OUT", os.path.join(B.WEB, "fields")); os.makedirs(out, exist_ok=True); ages = [int(x) for x in v] or sorted(B.ROT)
    ages = ages[len(ages) * k // n:len(ages) * (k + 1) // n]              # neighbours share their history: keep them together
    for a in ages:
        p = bake(a, out); print(a, os.path.getsize(p) // 1024, "kB", flush=True)
        for c in (_s, B._c):
            for o in [q for q in c if q < a]: del c[o]

if __name__ == "__main__": main()
