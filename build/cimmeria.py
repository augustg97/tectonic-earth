"""The ground of the Cimmerian ribbon, 245-180 Ma (3.26).

    python3 cimmeria.py [--jobs 4] [--check]     edits the shipped fields

WHY. The source has no terrain for Cimmeria at several keyframes. At 240 and 200
Ma it is a flat lens with a shelf of constant width round it; at 225-205 Ma the
western half is a plain at sea level cut off along a straight plate seam, beside
a shelf the source floods one keyframe and dries the next. 195 and 190 Ma are
drawn: highs along both margins, a shallow sea between them, islands in the west.

WHAT. One landscape, fixed to the ribbon's crust and used at every keyframe:
the highs and basins below, plus noise of the crust's own position. What changes
with age is how high each belt stands (HIGHS' curves) and how much of the ribbon
is dry (DRY). The shelf edge, the plate motions and every range the source did
draw stay as they are.

THE FRAME. The plate raster gives the ribbon one slot, and its rotation carries
the ribbon to nearly the same place in present-day coordinates at each age, to
within ~5-10 degrees: the source's outline does not ride the model's plate
exactly. FIT holds the small extra turn per keyframe that lays its shelf (and,
from 245 to 215 Ma, its northern arc) over 210 Ma's. The coordinates of the
tables are that frame's. They are near today's for Iran and Tibet, not equal.

THE EVIDENCE, for the pattern and its timing (the exact outlines are drawn):
  Middle Triassic   carbonate platforms, mostly under water (Elika, Shotori)
  late Carnian-early Norian   a gap in the record across Iran, put down to
                    Cimmerian uplift and erosion: the driest interval
  Norian-Early Jurassic   the Shemshak foreland of the Alborz fills with deltas
                    and shallow sea; the Gorgan high stays land
  Late Triassic-Early Jurassic   southern Qiangtang shallow marine; no Lower
                    Jurassic in northern and central Qiangtang: land
  (Zanchi and others 2009, The Eo-Cimmerian orogeny in north Iran; Hu and
  others 2022, Earth-Science Reviews; Mazaheri-Johari and others 2022, Palaeo-3)
"""
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import inland_seas as S

STATE = os.path.join(S.WEB, "cimmeria.json")
KM = 111.2

# age: (slot of the ribbon's plate, extra turn in degrees about x, y, z)
FIT = {
    245: (47, (-4.28, 8.79, 5.07)), 240: (47, (-2.68, 10.13, 3.76)),
    235: (None, (-5.0, 3.56, 6.59)),            # its slot is broken up here: halfway 230-240
    230: (47, (-2.86, 1.71, 0.73)), 225: (46, (-1.90, 0.10, -0.94)),
    220: (45, (-1.99, -0.64, -0.54)), 215: (42, (0.23, -0.83, -0.45)),
    210: (42, (0.0, 0.0, 0.0)), 205: (42, (-0.34, 1.23, 1.33)),
    200: (43, (-4.45, 3.30, 1.59)), 195: (43, (-2.01, -1.93, 3.29)),
    190: (44, (-2.78, -1.18, 1.90)), 185: (47, (-2.89, -0.32, 0.60)),
    180: (47, (-2.89, -0.32, 0.60)),
}

# the ribbon, generously: ocean inside it is left alone
WINDOW = [(38, 50), (50, 45), (62, 41.5), (74, 38.5), (84, 37.5), (94, 36), (101, 32),
          (104, 27), (104.5, 21), (101, 17), (92, 16), (80, 17), (68, 20), (56, 25), (46, 32), (36, 40)]

# how much of the ribbon's crust stands above the sea
DRY = [(245, .24), (240, .27), (235, .24), (230, .28), (225, .52), (220, .60), (215, .50),
       (210, .44), (205, .43), (200, .45), (195, .36), (190, .36), (185, .40), (180, .36)]
DRY_LAND_KEPT = 185        # from here on the source's dry interior stays dry: it gets hills, no sea

# name, spine (lon, lat), half-width km, height m, share of it by age
HIGHS = [
    ("Alborz-Gorgan margin", [(45, 41), (53, 38.4), (60, 37), (67, 36.4), (74, 35), (80, 33.5)],
     150, 1000, [(245, .15), (235, .2), (230, .35), (225, .8), (220, 1), (210, .75), (200, 1), (180, .9)]),
    ("Central Iranian spine", [(50, 36.3), (56, 34.2), (61, 32), (66, 30)],
     130, 480, [(245, .5), (230, .6), (220, 1), (200, .8), (180, .7)]),
    ("Sanandaj-Sirjan margin", [(50, 33), (57, 30), (63, 27.4), (69, 25.2)],
     120, 620, [(245, .1), (225, .35), (215, .6), (200, .9), (180, 1)]),
    ("Central Afghan block", [(67, 32.8), (72, 30.4), (77, 28.6), (81, 27)],
     170, 560, [(245, .4), (230, .5), (220, 1), (200, .9), (180, .8)]),
    ("Qiangtang arc", [(80, 32.3), (85, 33.2), (91, 32), (96, 29.6), (99.5, 26.5), (101.5, 22), (102.5, 18)],
     150, 1150, [(245, .15), (210, .25), (205, .6), (200, 1), (195, .6), (180, .3)]),
    ("South Lhasa margin", [(70, 24.8), (76, 22.6), (83, 20.8), (90, 20.7), (96, 22)],
     130, 760, [(215, 0), (205, .35), (200, .7), (195, 1), (180, 1)]),
    ("Central Lhasa highs", [(83, 26.4), (89, 26.2), (94, 24.8)],
     90, 330, [(245, .4), (220, .8), (200, .8), (180, .6)]),
]
LOWS = [
    ("Nayband-Tabas basin", [(54, 36.6), (60, 34.6), (65, 33.2)], 120, 330),
    ("Farah-Helmand trough", [(68, 28.2), (74, 26.2), (80, 24.2)], 120, 300),
    ("South Qiangtang shelf", [(79, 30.2), (85, 29.6), (91, 28.8), (96, 26.4)], 140, 380),
    ("Central Lhasa shelf", [(85, 23.6), (91, 23.7), (97, 24.2)], 110, 280),
]


FLAT_EAST = (225, 220)


def active(age):
    return FIT.get(int(age)) if age == int(age) else None


def ages():
    return sorted(FIT)


def _curve(c, age):
    c = sorted(c)
    return float(np.interp(age, [q[0] for q in c], [q[1] for q in c]))


def _turn(v):
    v = np.radians(np.asarray(v, float))
    t = np.linalg.norm(v)
    if t < 1e-9:
        return np.eye(3)
    k = v / t
    K = np.array([[0, -k[2], k[1]], [k[2], 0, -k[0]], [-k[1], k[0], 0]])
    return np.eye(3) + math.sin(t) * K + (1 - math.cos(t)) * K @ K


def frame(age):
    """Matrix from a past position to the tables' coordinates."""
    import crust_frame as CF
    slot, v = FIT[int(age)]
    if slot is None:
        A, B = CF._mats(age - 5)[FIT[age - 5][0]], CF._mats(age + 5)[FIT[age + 5][0]]
        R = B @ A.T
        t = math.acos(max(-1.0, min(1.0, (np.trace(R) - 1) / 2)))
        ax = np.array([R[2, 1] - R[1, 2], R[0, 2] - R[2, 0], R[1, 0] - R[0, 1]]) / (2 * math.sin(t))
        M = _turn(np.degrees(ax * t / 2)) @ A
    else:
        M = CF._mats(age)[slot]
    return _turn(v) @ M


def _spine(lon, lat, pts):
    """km to a polyline (local plane at each segment: they are short), and the
    distance along it."""
    best, along, run = np.full(lon.shape, 1e9, np.float32), np.zeros(lon.shape, np.float32), 0.0
    for (a, b), (c, d) in zip(pts, pts[1:]):
        k = math.cos(math.radians((b + d) / 2))
        x, y = (lon - a) * k * KM, (lat - b) * KM
        u, v = (c - a) * k * KM, (d - b) * KM
        L = math.hypot(u, v)
        t = np.clip((x * u + y * v) / (L * L), 0, 1)
        q = np.hypot(x - t * u, y - t * v)
        m = q < best
        best = np.where(m, q, best)
        along = np.where(m, run + t * L, along)
        run += L
    return best, along


def _smooth(x):
    x = np.clip(x, 0.0, 1.0)
    return x * x * (3 - 2 * x)


def _noise(P, km, seed, octaves=3):
    import precambrian as PRE
    n = PRE.fbm3(P.reshape(3, -1) * (6371.0 / km), seed, octaves=octaves).reshape(P.shape[1:]) - 0.5
    return (n / 0.13).astype(np.float32)        # about unit rms, and the same at every age


def _landscape(P, age):
    """Metres above an arbitrary level, at the ribbon's own coordinates."""
    lon = np.degrees(np.arctan2(P[1], P[0]))
    lat = np.degrees(np.arcsin(np.clip(P[2], -1, 1)))
    # the belts bend and pinch: their spines are read through a warped position
    w1, w2 = _noise(P, 420, 301), _noise(P, 420, 307)
    lo = lon + (1.0 * w1 + 0.35 * _noise(P, 130, 311)) / np.cos(np.radians(lat))
    la = lat + 1.0 * w2 + 0.35 * _noise(P, 130, 313)
    along = 0.75 + 0.35 * _noise(P, 330, 317)
    h = np.zeros(lon.shape, np.float32)
    for _n, pts, wide, top, c in HIGHS:
        g = _curve(c, age)
        if g > 0:
            d, _ = _spine(lo, la, pts)
            h = h + (g * top * np.clip(along, 0.15, 1.5) * np.exp(-0.5 * (d / wide) ** 2)) ** 3
    h = np.cbrt(h)                             # where two belts meet, the higher one, not the sum
    for _n, pts, wide, deep in LOWS:
        d, _ = _spine(lo, la, pts)
        h = h - deep * np.exp(-0.5 * (d / wide) ** 2)
    broad = _noise(P, 450, 331)
    fine = 38 * _noise(P, 65, 347) + 24 * _noise(P, 28, 349, 2)
    n = 85 * broad + 55 * _noise(P, 170, 337)
    up = np.clip(h / 500.0, 0, 1.6)            # hills are rougher than plains
    return h + n * (0.85 + 0.4 * up) + fine * (0.5 + 0.9 * up), broad, fine


def apply(Z, age, verbose=False):
    """The ribbon's ground put into Z (metres, row 0 = north)."""
    if not active(age):
        return Z
    from PIL import Image, ImageDraw
    from scipy.ndimage import gaussian_filter, distance_transform_edt
    H, W = Z.shape
    M = frame(age)
    # the window in the past world, by its box
    def unit(lon, lat):
        a, b = np.radians(lon), np.radians(lat)
        return np.stack([np.cos(b) * np.cos(a), np.cos(b) * np.sin(a), np.sin(b)])
    edge = []
    for (a, b), (c, d) in zip(WINDOW, WINDOW[1:] + WINDOW[:1]):
        t = np.linspace(0, 1, 12)
        edge.append(unit(a + (c - a) * t, b + (d - b) * t))
    q = M.T @ np.concatenate(edge, 1)
    qlo, qla = np.degrees(np.arctan2(q[1], q[0])), np.degrees(np.arcsin(q[2]))
    x0, x1 = int((qlo.min() + 180 - 3) / 360 * W), int((qlo.max() + 180 + 3) / 360 * W)
    y0, y1 = int((90 - qla.max() - 3) / 180 * H), int((90 - qla.min() + 3) / 180 * H)
    if age in FLAT_EAST:
        x1, y1 = min(W, x1 + int(30 / 360 * W)), min(H, y1 + int(8 / 180 * H))
    assert qlo.max() - qlo.min() < 120 and x0 >= 0 and x1 <= W, "the ribbon crosses the date line"
    z = np.asarray(Z[y0:y1, x0:x1], np.float32)
    LO, LA = np.meshgrid((np.arange(x0, x1) + .5) / W * 360 - 180, 90 - (np.arange(y0, y1) + .5) / H * 180)
    P = np.einsum("ij,jkl->ikl", M, unit(LO, LA))
    lon, lat = np.degrees(np.arctan2(P[1], P[0])), np.degrees(np.arcsin(np.clip(P[2], -1, 1)))
    im = Image.new("L", (1000, 500))
    ImageDraw.Draw(im).polygon([((a - 30) * 10, (55 - b) * 10) for a, b in WINDOW], fill=255)
    win = gaussian_filter(np.asarray(im, np.float32) / 255, 12)
    win = win[np.clip(((55 - lat) * 10).astype(int), 0, 499), np.clip(((lon - 30) * 10).astype(int), 0, 999)]
    win = _smooth((win - 0.35) / 0.6)
    # ... on its crust, standing off the shelf break
    px = 180.0 / H * KM
    crust = gaussian_filter((z > -330).astype(np.float32), 1.0) > 0.5
    off = distance_transform_edt(crust) * px * 0.9
    inner = _smooth((off - 35.0) / 90.0)
    # ... and not where the source drew a range of its own
    c = np.clip(z, -100, 3000)
    s = 60.0 / px
    rough = np.sqrt(np.maximum(gaussian_filter((c - gaussian_filter(c, s)) ** 2, s), 0))
    real = _smooth((gaussian_filter(c, 25.0 / px) - 60.0) / 160.0) * _smooth((rough - 14.0) / 30.0)
    real = _smooth(gaussian_filter(real, 22.0 / px) * 1.5)
    w = win * inner
    T, broad, fine = _landscape(P, age)
    # the margin sinks toward the break, by more in some places than in others
    T = T - 260.0 * np.exp(-np.maximum(off * np.clip(1 + 0.5 * broad, 0.45, 2.2) - 40.0, 0) / 130.0)
    # the source's ranges are smooth tents before 215 Ma: valleys and spurs on them
    z0 = z
    z = z + win * real * (z > 60) * fine * 1.7 * np.clip(gaussian_filter(np.maximum(z, 0), 3) / 600.0, 0, 1.6)
    z = np.where((z0 > 0) & (z <= 1), 1.0, z)
    # the sea's level on it: the share of the ribbon that is dry, ranges included
    area = (np.cos(np.radians(LA)) * win * crust)
    want = _curve(DRY, age)
    lo, hi = -900.0, 900.0
    for _ in range(26):
        b = 0.5 * (lo + hi)
        got = (area * ((1 - w * (1 - real)) * z + w * (1 - real) * (T + b) > 0)).sum() / area.sum()
        lo, hi = (b, hi) if got < want else (lo, b)
    T = T + b
    # a shelf sea is shallow, a coastal plain low, whatever the sum above came to
    T = np.where(T < 0, -130.0 * np.tanh(-T / 170.0) - 4.0, T * T / (T + 60.0) + 3.0)
    if age <= DRY_LAND_KEPT:
        low = 45.0 + 0.22 * np.maximum(T, -130.0) + 0.5 * fine
        T = np.where((gaussian_filter((z0 > 2).astype(np.float32), 5) > 0.5) & (T < low), np.maximum(low, 4.0), T)
    k = w * (1 - real)
    out = (1 - k) * z + k * T
    if age in FLAT_EAST:
        # Sibumasu to Indochina, at exactly sea level in the source: low ground
        flat = (np.abs(z0 + 4) < 34) & (rough < 14)
        reach = _smooth((lon - 94) / 6) * _smooth((130 - lon) / 8) * _smooth((lat - 1) / 6) * _smooth((44 - lat) / 6)
        reach = reach * _smooth(np.minimum(np.arange(z.shape[1])[::-1], 60) / 60.0)
        f = _smooth(gaussian_filter(flat.astype(np.float32), 3) * 2.2 - 1.0) * inner * (z0 > -20) * reach
        g = 62.0 + 34.0 * broad + 26.0 * _noise(P, 170, 353) + 0.35 * fine
        g = np.where(g < 0, -25.0 * np.tanh(-g / 40.0), g) + 3.0
        out = out * (1 - f * (1 - k)) + g * f * (1 - k)
    if verbose:
        dry = lambda q: (area * (q > 0)).sum() / area.sum()
        print("  %4d Ma: dry share %.2f -> %.2f, highest new ground %.0f m, source ranges kept on %.0f%%"
              % (age, dry(z), dry(out), (out * (k > .5)).max(), 100 * (area * real).sum() / area.sum()), flush=True)
    R = np.array(Z, np.float32)
    R[y0:y1, x0:x1] = out
    return R


def _one(age):
    return S._flood_one(age, apply)


def main():
    """The shipped fields: _e and _r of the ages above, once each. Then
    rederive_fields.py --ages ..., cimmeria.py --settle OLD_FIELDS, build_foreland,
    labels, sheets (README 5.21)."""
    from concurrent.futures import ProcessPoolExecutor
    if "--settle" in sys.argv:
        i = sys.argv.index("--settle")
        return S.settle(sys.argv[i + 1], [int(a) for a in sys.argv[i + 2:]] or ages(), both=True)
    path = lambda a: os.path.join(S.WEB, "fields", S._stem(a) + "_e.avif")
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    todo = [a for a in ages() if mark.get(S._stem(a)) != S._digest(path(a))]
    print("%d keyframes to do, %d done" % (len(todo), len(ages()) - len(todo)), flush=True)
    if "--check" in sys.argv:
        return 1 if todo else 0
    jobs = int(sys.argv[sys.argv.index("--jobs") + 1]) if "--jobs" in sys.argv else 3
    softp = os.path.join(S.WEB, "rain_soft.json")
    soft = json.load(open(softp)) if os.path.exists(softp) else {}
    with ProcessPoolExecutor(jobs) as ex:
        for a, e, r, lo, hi in ex.map(_one, todo):
            mark[S._stem(a)] = e
            soft[S._stem(a) + "_r.webp"] = r
            print("  %4d Ma  rain on land %+.2f .. %+.2f" % (a, lo, hi), flush=True)
            json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
            json.dump(soft, open(softp, "w"), indent=0, sort_keys=True)
    print("next: python3 rederive_fields.py --ages " + ",".join(map(str, todo)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
