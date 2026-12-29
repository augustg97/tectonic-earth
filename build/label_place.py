"""Where every name stands, keyframe by keyframe: the last word (3.24).

    build_webdata.build_labels() calls place(out, rec) after its own passes.

Until 3.24 a name's position was decided twice. The build tracked it on its
plate, and then the app moved it again as it was drawn: snapLabel looked for a
12 x 8 degree patch of the "right" medium within 14 degrees of a tracked name
and 90 degrees of an untracked one. It moved 174 of 341 names by more than two
degrees at some age, and 24 names were authored where they stood in their own
era, had no track, and relied on that search: the Navajo Erg stood in the
Pacific and Rodinia's name hopped onto whichever fragment was largest. Nothing
in the build could see any of it.

Now the build decides and the app draws what it is given. Each name is one of:

  crust   it is a piece of ground (a range, a craton, a desert, a sea that
          flooded a continent). Its coordinate in features.LABELS is a PRESENT-
          DAY one, and it rides the crust there: PALEOMAP to 540 Ma, the
          craton's own pose before that (crust_frame / platerot.json).
  gap     it is water between moving shores (an ocean, a strait): it sits in the
          gap between two or more present-day margins, each carried back on its
          own plate (GAPS).
  ridge   it is a spreading axis: the nearest ridge drawn on the map to the
          middle of its two margins (RIDGES).
  given   the track the passes before this one built is already the answer
          (continents carried as the mean of their fragments, the wide oceans,
          the seeded plateaus).

A name may then step aside a few degrees, onto land for a land feature and into
water for a sea, on the same crust. The step is chosen for the whole of its
life at once, so it does not twitch from one keyframe to the next, and if there
is no such ground nearby it stays where it belongs: the right place on a coarse
map beats the wrong place on the right colour.
"""
import json
import math
import os

import numpy as np
from PIL import Image

import crust_frame as CF

STEP = 5
GRID = (1440, 720)

# Water between margins: present-day points on its shores, each on its own plate.
GAPS = {
    "Tethys Ocean": [(55, 22), (80, 28), (54, 36), (88, 33)],       # Arabia, India | Iran, Tibet
    "Viking Corridor": [(-22, 72), (-24, 69), (10, 63), (14, 67)],   # East Greenland | Norway
    "Hispanic Corridor": [(-82, 28), (-88, 20), (-72, 9), (-65, 8)], # Florida, Yucatan | Venezuela
    "Tasman Sea": [(151, -34), (148, -42), (171, -43), (166, -22)],  # Australia | Zealandia
    "Mongol-Okhotsk Ocean": [(108, 53), (125, 56), (112, 46), (122, 47)],  # Siberia | Amuria
    "Iapetus Ocean": [(-70, 47), (-55, 50), (-30, 70), (10, 60), (16, 62)],  # Laurentia | Baltica
    "Rheic Ocean": [(-7, 32), (-12, 20), (5, 12), (-3, 52), (-63, 45), (2, 50)],  # Gondwana | Avalonia
    "Palaeo-Tethys": [(33, 39), (55, 32), (88, 32), (68, 48), (95, 58), (78, 45)],  # Cimmeria | Laurasia
    "Ural Ocean": [(52, 58), (58, 55), (85, 62), (75, 60), (65, 50)],
    "Tornquist Sea": [(19, 53), (24, 50), (-3, 52), (3, 51)],        # Baltica | Avalonia
    "Indian Ocean": [(79, 12), (48, -8), (114, -28), (78, -67)],     # India, East Africa | Australia, Antarctica
    "Mozambique Ocean": [(22, -2), (28, -24), (79, 22), (75, -71)],  # Congo, Kalahari | India, East Antarctica (block centres)
    "Adamastor Ocean": [(-57, -4), (-57, -4), (22, -2), (28, -24)], # Amazonia | Congo, Kalahari (block centres)
}
# Precambrian names whose ground has since moved to another continent: the block
# of the generated world that carries them, and where on it, as that block's
# present-day coordinate. Sao Francisco was the Congo craton's western end.
# The Cadomian arc stood on the northern edge of West Africa, and Pannotia is
# named on Amazonia, the block both of its halves were still touching.
ADDRESS = {"Sao Francisco Craton": ("Congo", 9.0, -5.0),
           "Cadomian Belt": ("WestAfrica", -6.0, 32.0),
           "Pannotia": ("Amazonia", -54.0, -12.0)}
# Crust that no longer exists where it was: it rides this plate point, and stood
# at that coordinate of the same plate. Greater India lay north of the Himalaya.
RIDES = {"Greater India": ((78.0, 22.0), (82.0, 34.0))}
# Names whose own ground is drawn coarsely: how far they may look for it.
REACH = {"Karoo Proglacial Lakes": 8.0, "Pontide Arc": 7.0}
# Blocks small enough that eight degrees is another country.
SMALL = {"Anatolide-Tauride Block": 3.0, "Tarim Block": 4.0, "Amuria": 5.0, "Annamia": 4.0,
         "Avalonia": 4.0, "Kazakhstania": 5.0, "North China": 5.0, "South China": 5.0, "India": 5.0}
# A narrow sea that was nonetheless floored by ocean crust.
DEEP = {"Tornquist Sea"}
# Spreading axes: the two margins the axis runs between.
RIDGES = {
    "Mid-Atlantic Ridge": [(-75, 32), (-17, 18)],    # the Central Atlantic, where it began
    "Southwest Indian Ridge": [(32, -28), (35, -69)],
    "Carlsberg Ridge": [(51, 9), (73, 16)],
    "Reykjanes Ridge": [(-43, 61), (-4, 57)],
    "Gakkel Ridge": [(60, 81), (-170, 88.5)],        # the Barents shelf | the Lomonosov Ridge
    "Pacific-Antarctic Ridge": None,       # no shore on its Pacific side: nearest ridge to the coordinate
    "East Pacific Rise": None,
}
# Features of an ocean floor that rides one plate.
FLOOR = {"Ninetyeast Ridge", "Emperor Seamounts"}
# The passes before this one already have the right answer.
GIVEN = {"Pacific Ocean", "Atlantic Ocean", "Arctic Ocean", "Panthalassa",
         "Panthalassic Ocean", "Panthalassic (proto)", "Mirovia", "Neo-Panthalassa",
         "Nazca Ridge", "Arctic Azolla Bloom", "Piedmont-Ligurian Ocean",
         "Southern Ocean", "Gulf of Mexico", "Central American Sea"}
# Ground that is under water, or that the name does not claim is dry: stay on the crust.
WET_OK = {"Wallacea", "Beringia", "Sundaland", "Sahul", "Doggerland", "Yakutat Terrane",
          "Red Sea Rift", "Gulf of California", "West Antarctic Rift", "Avalon Deep-Water Realm",
          "Lago Mare (Messinian Mediterranean)", "Black Sea (Paratethys remnant)",
          "Caspian Sea (Paratethys remnant)", "Baltic Ice Lake", "Lake Vostok"}
# Carried as the mean of their pieces by the passes before this one.
MEANS = {"Cimmeria", "Central Asian Orogenic Belt"}
LAND_REACH = {"continent": 8.0, "island": 4.0, "lake": 2.0}
DEFAULT_REACH = 4.0
SEA_REACH = 6.0


# ---------------------------------------------------------------- the map ----
_Z = {}


def ground(age):
    """Elevation (m) of a keyframe on a quarter-degree grid."""
    age = int(round(age / STEP)) * STEP
    if age not in _Z:
        p = os.path.join(CF.WEB, "fields", CF.key_name(age) + "_e.avif")
        x = np.asarray(Image.open(p).convert("L").resize(GRID, Image.BOX), np.float32) / 127.5 - 1.0
        _Z[age] = (np.sign(x) * x * x * 8000.0).astype(np.float32)
    return _Z[age]


def _cell(lon, lat):
    w, h = GRID
    return (np.clip(((90.0 - np.asarray(lat)) / 180.0 * h).astype(int), 0, h - 1),
            (((np.asarray(lon) + 180.0) / 360.0 * w).astype(int)) % w)


def height(age, lon, lat):
    y, x = _cell(np.float64(lon), np.float64(lat))
    return float(ground(age)[y, x])


_SUM = {}


def _share(age, lon, lat, half, land):
    """Share of a box of +-half degrees of latitude (widened with it) that is land."""
    if age not in _SUM:
        g = (ground(age) > 0).astype(np.float64)
        _SUM[age] = np.pad(np.concatenate([g, g, g], 1).cumsum(0).cumsum(1), ((1, 0), (1, 0)))
    S = _SUM[age]
    w, h = GRID
    y, x = _cell(lon, lat)
    d = max(1, int(round(half / 180.0 * h)))
    dx = np.minimum(w // 3, np.round(d / np.maximum(0.12, np.cos(np.radians(lat))))).astype(int)
    y0, y1 = np.maximum(0, y - d), np.minimum(h, y + d + 1)
    x0, x1 = x + w - dx, x + w + dx + 1
    f = (S[y1, x1] - S[y0, x1] - S[y1, x0] + S[y0, x0]) / ((y1 - y0) * (x1 - x0))
    return f if land else 1.0 - f


# ------------------------------------------------------- positions on crust ----
def slot_of(age, lon, lat, reach=8.0):
    """The craton under a point of a Precambrian keyframe: the drawn block there,
    or the nearest one."""
    from precambrian import craton_owner
    own = craton_owner(age, 360, 180)
    y, x = np.nonzero(own >= 0)
    X = CF.unit((x + 0.5) - 180.0, 90.0 - (y + 0.5))
    k = int(np.argmax(X @ CF.unit(lon, lat)))
    return int(own[y[k], x[k]])


def crust_track(lon, lat, a0, a1, rec, craton=None):
    """[(age, lon, lat)] for the crust at a present-day coordinate."""
    out = []
    if a0 <= 540:
        end = min(540, max(5, int(math.ceil(a1 / STEP)) * STEP))
        tr, _ = rec.track(lon, lat, end)
        out = [(a, x, y) for a, x, y in tr]
        # to the keyframe beyond the window, so a name never stops short of it
        # (carried on as it was moving: the raster's plate there may not be its own)
        while len(out) > 1 and end - 10 <= out[-1][0] < end:
            u, v = CF.unit(*out[-2][1:]), CF.unit(*out[-1][1:])
            w = 2.0 * float(u @ v) * v - u
            out.append((out[-1][0] + STEP,) + CF.lonlat(w))
    if a1 > 540:
        import precambrian as PRE
        if craton is None:
            at = out[-1][1:] if out else tuple(rec.track(lon, lat, 540)[0][-1][1:])
            k = slot_of(545, *at)
        else:
            k = PRE.CRATON_NAMES.index(craton)
        # the coordinate that gives the 540 Ma position, so the track is unbroken
        P = CF.unit(lon, lat)
        if out:
            P = CF._mats(545)[k] @ CF.unit(*out[-1][1:])
        for a in range(545, int(math.ceil(a1 / STEP)) * STEP + 1, STEP):
            if a <= 1000:
                out.append((a,) + CF.lonlat(CF._mats(a)[k].T @ P))
    return out


def ride_track(on, at, a0, a1, rec):
    """Track of a vanished piece of a plate: `at`, in the frame of the plate under `on`."""
    out = []
    for a, x, y in _clip(crust_track(on[0], on[1], a0, a1, rec), a0, a1):
        M = CF._mats(a)[CF.slot_at(a, x, y)]
        out.append((a,) + CF.lonlat(M.T @ CF.unit(*at)))
    return out


def mean_track(points, a0, a1, rec):
    trs = [{a: (x, y) for a, x, y in crust_track(p[0], p[1], a0, a1, rec)} for p in points]
    out = []
    for a in range(int(a0 // STEP) * STEP, int(math.ceil(a1 / STEP)) * STEP + 1, STEP):
        v = [CF.unit(*t[a]) for t in trs if a in t]
        if len(v) >= max(1, len(points) - 1):
            out.append((a,) + CF.lonlat(np.mean(v, 0) / np.linalg.norm(np.mean(v, 0))))
    return out


_RIDGE = {}


def ridge_points(age):
    if not _RIDGE:
        d = json.load(open(os.path.join(CF.WEB, "plates_time.json")))
        for k, v in d.items():
            q = [p for b in v["b"] if b["c"] == "ridge" for p in b["p"]]
            _RIDGE[int(k)] = np.array(q, float) if q else np.zeros((0, 2))
    return _RIDGE.get(int(age), np.zeros((0, 2)))


# -------------------------------------------------------------- the step aside ----
def _offsets(reach):
    out = [(0.0, 0.0)]
    r = 1.0
    while r <= reach + 1e-6:
        n = max(8, int(round(2 * math.pi * r / 1.2)))
        out += [(r * math.cos(2 * math.pi * k / n), r * math.sin(2 * math.pi * k / n)) for k in range(n)]
        r += 1.0 if r < 8.0 else 2.0
    return np.array(out)


def settle(base, land, reach, same_crust, half=1.5, stiff=1.5, pull=1.0, deep=False):
    """Choose, for the whole track at once, how far the name steps aside.

    base: [(age, lon, lat)]. Cost at a keyframe: the distance stepped, plus the
    wrong medium under the name and around it, plus leaving its own crust; cost
    between keyframes: `stiff` per degree the step changes. The cheapest path is
    found exactly (dynamic programming over a fixed set of steps)."""
    off = _offsets(reach)
    d = np.hypot(off[:, 0], off[:, 1]) * pull
    T = stiff * np.hypot(off[:, None, 0] - off[None, :, 0], off[:, None, 1] - off[None, :, 1])
    cost, back, pos = None, [], []
    for age, lon, lat in base:
        la = np.clip(lat + off[:, 1], -89.0, 89.0)
        lo = ((lon + off[:, 0] / max(0.1, math.cos(math.radians(lat))) + 180.0) % 360.0) - 180.0
        z = ground(age)[_cell(lo, la)]
        wrong = (z <= 0) if land else (z >= -5.0)
        c = d + (18.0 if deep else 9.0) * wrong + 5.0 * (1.0 - _share(int(age), lo, la, half, land))
        if deep:                          # an ocean's name belongs over ocean floor
            c = c + 5.0 * (z > -1500.0)
        if same_crust and 0 <= age <= 1000:
            s0 = CF.slot_at(age, lon, lat)
            M = CF._mats(age)
            h0 = M[s0] @ CF.unit(lon, lat)
            for i in range(1, len(off)):
                s = CF.slot_at(age, lo[i], la[i])
                if s != s0:
                    h = M[s] @ CF.unit(lo[i], la[i])
                    if math.degrees(math.acos(max(-1, min(1, float(h @ h0))))) > d[i] / pull + 3.0:
                        c[i] += 12.0
        pos.append((lo, la))
        if cost is None:
            cost = c
            continue
        t = cost[None, :] + T
        k = t.argmin(1)
        back.append(k)
        cost = t[np.arange(len(off)), k] + c
    k = int(np.argmin(cost))
    path = [k]
    for b in reversed(back):
        k = int(b[k])
        path.append(k)
    path.reverse()
    return [(b[0], float(p[0][i]), float(p[1][i])) for b, p, i in zip(base, pos, path)]


def _window(l):
    return min(l["a0"], l["a1"]), max(l["a0"], l["a1"])


def _clip(tr, lo, hi):
    a, b = math.floor(lo / STEP) * STEP, math.ceil(hi / STEP) * STEP
    return [t for t in tr if a <= t[0] <= b]


def place(out, rec, plateaus=(), cratons=None):
    """Rewrite every label's past track. The future half is left as it is."""
    cratons = cratons or {}
    n = 0
    for l in out:
        lo, hi = _window(l)
        if hi < 0:
            continue
        lo = max(0, lo)
        name, water = l["n"], l["t"] in ("sea", "ocean")
        old = l.get("tr") or []
        given = [tuple(t) for t in old if t[0] >= 0] or None
        fut = [list(t) for t in old if t[0] < 0]
        if hi < 1.0 and not fut:
            l.pop("tr", None)            # younger than any step of the map: it has not moved
            continue
        if name in plateaus:
            continue
        if name in GIVEN:
            base = given or [(a, l["lon"], l["lat"]) for a in
                             range(int(lo // STEP) * STEP, int(math.ceil(hi / STEP)) * STEP + 1, STEP)]
            base = [b for b in base if b[0] % STEP == 0]
            for a in range(int(base[0][0]) - STEP, int(lo // STEP) * STEP - 1, -STEP):
                base.insert(0, (a,) + tuple(base[0][1:]))
            for a in range(int(base[-1][0]) + STEP, int(math.ceil(hi / STEP)) * STEP + 1, STEP):
                base.append((a,) + tuple(base[-1][1:]))
            sea = l["t"] == "sea"
            tr = settle(_clip(base, lo, hi), False, 3.0 if sea else 12.0, False,
                        1.5 if sea else 4.0, pull=1.0 if sea else 0.6, deep=not sea)
        elif name in GAPS:
            sea = l["t"] == "sea"
            tr = settle(_clip(mean_track(GAPS[name], lo, hi, rec), lo, hi), False,
                        9.0 if sea else 16.0, False, 1.5 if sea else 3.0, pull=1.0 if sea else 0.6,
                        deep=not sea or name in DEEP)
        elif name in RIDGES:
            if RIDGES[name]:
                base = mean_track(RIDGES[name], lo, hi, rec)
            else:
                base = [(a, l["lon"], l["lat"]) for a in range(0, int(math.ceil(hi / STEP)) * STEP + 1, STEP)]
            tr, prev = [], (l["lon"], l["lat"])
            for a, x, y in _clip(base, lo, hi):
                q = ridge_points(a)
                if len(q):
                    Q = CF.unit(q[:, 0], q[:, 1])
                    dry = np.array([height(a, *p) > -200.0 for p in q])
                    da = 15.0 * dry + np.degrees(np.arccos(np.clip(Q @ CF.unit(x, y), -1, 1)))
                    dp = np.degrees(np.arccos(np.clip(Q @ CF.unit(*prev), -1, 1)))
                    k = int(np.argmin(da + dp))
                    if da[k] < 5.0 or not RIDGES[name] and da[k] < 20.0:
                        x, y = q[k]
                prev = (float(x), float(y))
                tr.append((a,) + prev)
        elif name in MEANS:
            if not given:
                continue
            b = _clip(given, lo, hi)
            tr = settle(b, True, LAND_REACH["continent"], False, 2.0, 1.0)
        else:
            c, x, y = ADDRESS.get(name, (cratons.get(name), l["lon"], l["lat"]))
            base = _clip(crust_track(x, y, lo, hi, rec, c), lo, hi)
            if name in RIDES:
                base = ride_track(*RIDES[name], lo, hi, rec)
            if not base:
                continue
            if name in FLOOR or name in WET_OK:
                tr = base
            elif water:
                tr = settle(base, False, SEA_REACH, True)
            else:
                # the generated Precambrian coast is nobody's survey: more room there
                reach = max(LAND_REACH.get(l["t"], DEFAULT_REACH), 8.0 if hi > 545 else 0.0,
                            REACH.get(name, 0.0))
                if lo <= 540:
                    reach = min(reach, SMALL.get(name, reach))
                tr = settle(base, True, reach, True)
        if not fut and _window(l)[0] < 0 and l["t"] == "ocean":
            # An ocean with no future track is a dot in a basin that is closing
            # round it: let it drift to where the water still is.
            first = tr[0]
            ahead = [(a,) + tuple(first[1:]) for a in range(-int(-_window(l)[0] // STEP) * STEP, 0, STEP)]
            fut = [[int(a), round(((x + 180.0) % 360.0) - 180.0, 1), round(y, 1)] for a, x, y in
                   settle(ahead + [first], False, 24.0, False, 3.0, pull=0.6, deep=True)[:-1]]
        l["tr"] = fut + [[int(a), round(((x + 180.0) % 360.0) - 180.0, 1), round(y, 1)] for a, x, y in tr]
        n += 1
    return n


def steady_future(out):
    """Pangaea Proxima was named at the middle of the largest landmass, which
    leapt 23 degrees in the keyframe where the Americas joined it. It is named
    beside Africa, the piece everything else arrives at, for all of its life."""
    by = {l["n"]: l for l in out}
    l, on = by.get("Pangaea Proxima"), by.get("Africa")
    if not l or not on:
        return
    at = {t[0]: t[1:] for t in on["tr"]}
    l["tr"] = [[t[0], round(((at[t[0]][0] + 24.0 + 180.0) % 360.0) - 180.0, 1), round(at[t[0]][1] - 3.5, 1)]
               for t in l["tr"] if t[0] in at] or l["tr"]
