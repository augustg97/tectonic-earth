"""Where the ice was: one small map per keyframe, `_i.webp` (3.28).

    python3 ice_field.py [--only 300,445] [--preview DIR]
    python3 ice_field.py --refresh-present notes/phan_0000_i.webp new/fields/phan_0000_i.webp

Until 3.27 ice was a temperature test, and the temperature is a function of
latitude, so every sheet on land and every pack on the sea ended on a parallel:
the edge strayed 0.6 to 2.2 degrees from a circle at any age. Real ice does not
do that. Sheets grow outward from a few high, snowy centres and merge or stay
apart; sea ice reaches equatorward down the cold western side of an ocean and
is held back on the eastern side, where the warm drift runs poleward.

So the margin is now a MAP. Each keyframe gets two signed fields in units that
read like degrees C past the freezing line (positive is ice, zero is the edge):

    land   thermal potential (latitude, height, how far inland)
           + a bonus around each ice centre the geological record names, carried
             from its present-day address to the keyframe by the plate model
           + lobes, a noise fixed to the crust so a margin does not boil
    sea    thermal potential + the boundary currents + enclosure

and each is then shifted by ONE number so that the area under ice equals the
area the record supports (LAND_ICE, SEA_ICE). The areas are the claim; the
outline is a reconstruction in the style of real sheets, and MODEL-GAPS says so.

TODAY IS SURVEYED. At 0 Ma the land field is the distance to the real outline
(Natural Earth's glaciated areas and Antarctic ice shelves, public domain, in
present_ice.json), so Greenland, Ellesmere, Iceland, Svalbard and Patagonia
have their own shapes. Apart from the two Patagonian icefields, ice masses
under SHEET_KM2 and everything between 48 N and 48 S are mountain glaciers:
far smaller than a texel, so the shader places
them by height, and this file tells it how far to move the glacier line there
(blue less red, 20 m a step; every other file is grey, which means no move).

A SNOWBALL HAS NO CENTRES: there the thermal test stands, with a wider wander.

THE FILE. 1024x1024 (512x512 until 3.38), grey: the land field on top, the sea
field below, north up, each 1024x512. The app packs it into the keyframe's small-field stack, because
the terrain shader has no texture unit to spare (README 7.17). Encoded
128 + 10*value, so +-12.7; the lossy codec's error is about 0.1.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
W, H = 1024, 512                # working grid
SHIFT_M = 20.0


def survey_fraction(x0, y0, w, h, min_area):
    """Resolve even a narrow field crossing between texel centres (3.57)."""
    k = 64
    im = Image.new("L", (w * k, h * k))
    draw = ImageDraw.Draw(im)
    with open(os.path.join(HERE, "present_ice.json")) as src:
        for poly in json.load(src):
            x, y = np.array(poly[0]).reshape(-1, 2).T
            if ((x.max()+180)*W/360 < x0 or (x.min()+180)*W/360 > x0+w or
                    (90-y.min())*H/180 < y0 or (90-y.max())*H/180 > y0+h):
                continue
            area = abs(np.sum(x * np.roll(y, 1) - y * np.roll(x, 1))) * 0.5
            area *= 111**2 * np.cos(np.radians(y.mean()))
            if area > min_area:
                for n, ring in enumerate(poly):
                    u, v = np.array(ring).reshape(-1, 2).T
                    draw.polygon(list(zip(((180 + u) * W / 360 - x0) * k,
                                          ((90 - v) * H / 180 - y0) * k)), fill=int(n == 0))
    return np.asarray(im).reshape(h, k, w, k).mean((1, 3))


def present_ranges(g):
    """Refine the two ranges in the packed land half, before WebP encoding (3.57)."""
    # In the Karakoram the smoothed shift saturates even between icefields (3.57).
    x0, y0 = int((180 + 73) * W / 360), int((90 - 38) * H / 180)
    w, h = 18, 13
    f = survey_fraction(x0, y0, w, h, 0)
    j, i = np.indices(f.shape)
    weight = np.clip(np.minimum.reduce([i, j, w-1-i, h-1-j]) / 3, 0, 1)
    rgb = g[y0:y0+h, x0:x0+w]
    shift = rgb[..., 2].astype(float) - rgb[..., 0]
    target = np.clip(160 - 1760*f, -920, 160) / SHIFT_M
    weight *= np.clip(-shift * SHIFT_M / 400, 0, 1)
    rgb[..., 2] = np.clip(np.rint(rgb[..., 2] + weight * (target - shift)), 0, 255)

    # Both Patagonian icefields straddle just two columns (3.57).
    x0, y0 = int((180 - 77) * W / 360), int((90 + 44) * H / 180)
    h, w = 30, 18
    f = survey_fraction(x0, y0, w, h, 3000)
    # Extend the signed field outside the northern cap for interpolation (3.57).
    j, i = np.indices(f.shape)
    dx = 40030 / W * np.cos(np.radians(90 - (y0 + j + 0.5) * 180 / H))
    field = np.full_like(f, -8.0)
    for y, x in zip(*np.where(f > 0.0)):
        d = np.hypot((i - x) * dx, (j - y) * 20015 / H)
        field = np.maximum(field, 2.8 * (f[y, x] - 0.33) - d / 10.0)
    rgb = g[y0:y0+h, x0:x0+w]
    delta = np.maximum(0, np.rint(128 + 10 * field) - np.maximum(48, rgb[..., 0]))
    rgb[:] = rgb + delta[..., None]   # keep blue less red


if __name__ == "__main__" and sys.argv[1:2] == ["--refresh-present"]:
    # Keep the decoded samples elsewhere, including the sea, bit for bit (3.57).
    import hashlib
    if hashlib.sha256(open(sys.argv[2], "rb").read()).hexdigest() != "239c287c83f5a068ab692acf2c1a37bc15496927a3b47e2df3cfa8adc3ff149a":
        sys.exit("ice_field: start from the 3.56 map; its own output would be moved a second time")
    g = np.array(Image.open(sys.argv[2]).convert("RGB"))
    present_ranges(g)
    Image.fromarray(g).save(sys.argv[3], lossless=True, method=6)
    sys.exit()

from scipy import ndimage as ndi

import crust_frame as CF
from climate import climate_at

FIELDS = os.path.join(HERE, "..", "web", "fields")
Z_RANGE = 8000.0
TEMP_REF = -0.55
CODE = 10.0

LON = (np.arange(W) + 0.5) / W * 360.0 - 180.0
LAT = 90.0 - (np.arange(H) + 0.5) / H * 180.0
LO, LA = np.meshgrid(LON, LAT)
XYZ = CF.unit(LO, LA)
AREA = np.cos(np.radians(LA))

# Fraction of LAND under ice sheets, and of the OCEAN under sea ice. The land
# column is what ice_audit.py's TARGETS bracket, with their sources; the sea
# column keeps the share 3.27 drew, which nothing in the record constrains
# closely before the Cenozoic. None = a snowball keyframe: the thermal test.
LAND_ICE = [(-70, 0), (-65, .006), (-50, .015), (-30, .035), (-10, .075), (0, .105), (5, .098), (10, .090), (15, .085),
            (20, .075), (25, .070), (30, .060), (34, .050), (35, .022), (40, 0), (125, 0), (140, .002), (145, .005), (150, .001), (155, 0),
            (255, .001), (260, .018), (270, .034), (280, .060), (290, .115), (300, .170), (315, .165), (325, .100),
            (330, .065), (335, .030), (340, .010), (345, 0), (350, 0), (355, .020), (360, .042), (365, .012), (370, 0),
            (425, 0), (430, .022), (435, .050), (440, .110), (445, .140), (450, .045), (455, .010), (460, 0), (535, 0), (540, .005),
            (550, .012), (560, .022), (570, .032), (580, .035), (590, .010), (600, .006), (610, .012), (620, .018),
            (625, .006), (630, 0), (660, 0), (1000, 0)]
SEA_ICE = [(-65, 0), (-45, .002), (-30, .013), (-10, .047), (0, .067), (5, .062), (15, .046), (25, .034), (34, .028),
           (35, .012), (40, 0), (135, 0), (145, .008), (150, 0), (255, 0), (260, .025), (280, .054), (300, .097), (315, .097),
           (330, .025), (340, 0), (350, 0), (360, .016), (365, .003), (370, 0), (425, 0), (430, .004), (440, .069), (445, .080),
           (450, .034), (460, .001), (465, 0), (535, 0), (545, .012), (560, .045), (570, .066), (580, .060), (600, .042),
           (610, .060), (620, .070), (625, .030), (630, 0), (660, 0), (1000, 0)]

# The centres: name, present-day lon, lat, radius in degrees, and the span it
# held ice in as (rise, full from, full to, gone) in Ma, oldest first. Late
# Palaeozoic after Isbell et al. 2012 and Fielding et al. 2008: many ice sheets
# at different times, moving from South America to Australia, never one mass.
CENTRES = [
    # Cenozoic
    ("Gamburtsev",        80, -80, 17, (40, 34, -40, -70)),
    ("Dronning Maud",     10, -76, 15, (38, 34, -40, -70)),
    ("Transantarctic",   150, -76, 14, (38, 34, -40, -70)),
    ("West Antarctica", -110, -79, 13, (32, 14, -10, -45)),
    ("Antarctic Peninsula", -64, -70, 6, (30, 12, -5, -30)),
    ("Greenland",        -40,  73, 11, (12, 2, -15, -45)),
    ("Ellesmere",        -78,  80, 6, (6, 1, -5, -20)),
    # Late Palaeozoic, west to east and old to young
    ("Bolivia-Paganzo",  -66, -24, 9, (340, 330, 316, 308)),
    ("Air",                9,  18, 7, (342, 326, 324, 320)),
    ("Parana",           -51, -25, 13, (335, 322, 300, 293)),
    ("Kaoko",             14, -20, 10, (330, 318, 298, 292)),
    ("Karoo-Cargonian",   26, -27, 14, (326, 315, 292, 284)),
    ("Ellsworth",        -85, -79, 10, (320, 312, 286, 278)),
    ("Victoria Land",    160, -78, 13, (320, 310, 285, 272)),
    ("Wilkes",           115, -72, 12, (318, 306, 282, 262)),
    ("Arabia",            54,  19, 9, (314, 306, 294, 288)),
    ("Ethiopia",          39,  10, 7, (314, 306, 296, 290)),
    ("India",             80,  21, 10, (310, 302, 292, 285)),
    ("Western Australia", 122, -24, 10, (312, 302, 290, 283)),
    ("Eastern Australia", 148, -31, 9, (332, 326, 262, 253)),
    ("Tasmania",         146, -42, 8, (306, 300, 278, 253)),
    # Late Devonian
    ("Solimoes-Peru",    -70, -10, 11, (368, 361, 357, 350)),
    ("Bolivia-Dev",      -65, -19, 10, (368, 361, 357, 350)),
    ("Parnaiba",         -45,  -7, 10, (366, 361, 357, 352)),
    # Hirnantian: one great sheet over north Africa, others round it
    ("Hoggar",             6,  23, 17, (456, 446, 442, 436)),
    ("Taoudeni",          -6,  21, 13, (454, 446, 442, 436)),
    ("Tibesti-Kufra",     20,  21, 13, (454, 446, 442, 436)),
    ("Arabian Shield",    42,  22, 9, (450, 446, 443, 438)),
    ("Table Mountain",    21, -31, 9, (450, 446, 442, 436)),
    ("Amazon",           -60,  -5, 11, (448, 443, 432, 425)),
    ("Bolivia-Sil",      -65, -20, 10, (446, 442, 430, 424)),
]
CENTRE_K = 14.0                 # how much colder a centre counts than its latitude
OFF_K = 6.0                     # ...and how much warmer the ground far from any


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def knots(tab, age):
    a = sorted(tab)
    return float(np.interp(age, [p[0] for p in a], [p[1] for p in a]))


def elevation(age):
    im = Image.open(os.path.join(FIELDS, CF.key_name(age) + "_e.avif")).convert("L").resize((W, H), Image.BOX)
    s = 2.0 * np.asarray(im, np.float32) / 255.0 - 1.0
    return np.sign(s) * s * s * Z_RANGE


def blur(a, deg):
    """Gaussian of a fixed ground size: rows wrap, and widen toward the poles."""
    k = deg / (180.0 / H)
    out = ndi.gaussian_filter1d(a, k, axis=0, mode="nearest")
    for y in range(H):
        out[y] = ndi.gaussian_filter1d(out[y], min(W / 6.0, k / max(0.03, AREA[y, 0])), mode="wrap")
    return out


def _lattice(seed):
    return np.random.RandomState(seed).rand(32, 32, 32).astype(np.float32)


def noise(P, freq, seed):
    """Value noise on the unit sphere, about zero, +-0.5."""
    L = _lattice(seed)
    q = P * freq + 64.0
    i = np.floor(q).astype(int)
    f = q - i
    f = f * f * (3 - 2 * f)
    out = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                w = (f[..., 0] if a else 1 - f[..., 0]) * (f[..., 1] if b else 1 - f[..., 1]) * (f[..., 2] if c else 1 - f[..., 2])
                out = out + w * L[(i[..., 0] + a) % 32, (i[..., 1] + b) % 32, (i[..., 2] + c) % 32]
    return out - 0.5


def crust_xyz(age):
    """Every cell's present-day address: what the lobes are fixed to."""
    if age == 0:
        return XYZ
    s = CF._slots(age)
    ph, pw = s.shape
    slot = s[(np.arange(H) * ph // H)[:, None], (np.arange(W) * pw // W)[None, :]]
    M = CF._mats(age)
    return np.einsum("hwij,hwj->hwi", M[np.minimum(slot, len(M) - 1)], XYZ)


def t_sea_level(lat, temp):
    s2 = np.sin(np.radians(lat)) ** 2
    return (26.0 - 24.0 * s2 - 26.0 * s2 ** 3) + (temp - TEMP_REF) * (4.0 + 15.0 * s2)


def weight(span, age):
    rise, a, b, gone = span
    if age >= rise or age <= gone:
        return 0.0
    if age > a:
        return float(ss(rise, a, age)) if rise != a else 1.0
    if age < b:
        return float(ss(gone, b, age))
    return 1.0


_PREV = {}


def centres_at(age):
    """[(name, lon, lat, radius, weight)] at a keyframe, on the drawn plates."""
    out = []
    for name, lo, la, r, span in CENTRES:
        w = weight(span, age)
        if w <= 0.01:
            continue
        q = (lo, la) if age == 0 else CF._then(age, lo, la)
        if q is None and age > 0:
            tr = {t[0]: t[1:] for t in CF.track(lo, la, age)}
            q = tr.get(age)
        if q is None:
            print("   no crust for", name, "at", age)
            continue
        if age > 100:                             # on this map a few tillites stand in the subtropics: no sheet there
            w *= float(ss(24, 38, abs(q[1])))
            if w <= 0.01:
                continue
        out.append((name, q[0], q[1], r, w))
    return out


SHEET_KM2 = 600.0


def present_mask(k=4):
    """Today's ice on a grid k times finer: (sheets and caps, mountain glaciers)."""
    im = Image.new("L", (W * k, H * k), 0)
    d = ImageDraw.Draw(im)
    for poly in json.load(open(os.path.join(HERE, "present_ice.json"))):
        for n, ring in enumerate(poly):
            p = [((x + 180.0) / 360.0 * W * k, (90.0 - y) / 180.0 * H * k) for x, y in zip(ring[::2], ring[1::2])]
            d.polygon(p, fill=0 if n else 255)
    a = np.asarray(im) > 127
    a[int((90 + 86) / 180.0 * H * k):] = True       # the pole itself: rings stop at -90 along the map's edge
    lab, n = ndi.label(a, np.ones((3, 3)))
    la = 90.0 - (np.arange(H * k) + 0.5) / (H * k) * 180.0
    cell = (40030.0 / (W * k)) * (20015.0 / (H * k)) * np.cos(np.radians(la))[:, None] * np.ones((1, W * k))
    size = ndi.sum(cell, lab, np.arange(n + 1))
    big = (size[lab] > SHEET_KM2) & a & (np.abs(la) > 48.0)[:, None]
    return big, a & ~big


def signed_km(b):
    """Distance to a fine mask's edge on the sphere at every cell of the working grid, positive inside."""
    from scipy.spatial import cKDTree
    k = b.shape[0] // H
    e = b ^ ndi.binary_erosion(b, border_value=1)
    y, x = np.nonzero(e)
    t = cKDTree(CF.unit((x + 0.5) / (W * k) * 360.0 - 180.0, 90.0 - (y + 0.5) / (H * k) * 180.0))
    d = t.query(XYZ.reshape(-1, 3))[0].reshape(H, W) * 6371.0
    return np.where(b[k // 2::k, k // 2::k], d, -d)


def glacier_shift(big, small):
    """Metres to move the glacier line today: down where the survey has glaciers, up where it has none."""
    k = big.shape[0] // H
    f = lambda m: m.astype(np.float32).reshape(H, k, W, k).mean((1, 3))
    s, b = blur(f(small), 0.35), blur(f(big), 0.5)
    m = 900.0 - 1250.0 * ss(0.0, 0.08, s) - 450.0 * ss(0.10, 0.45, s)
    w = ss(0.02, 0.25, b)                            # beside a sheet the sheet's own edge says where the ice is
    return blur(m * (1.0 - w) + 500.0 * w, 0.3)


def even(n, age):
    """Crust-fixed noise jumps where two plates meet, and drew the margin a corner there: ease it over the seam."""
    if age == 0:
        return n
    s = CF._slots(age)
    s = s[(np.arange(H) * s.shape[0] // H)[:, None], (np.arange(W) * s.shape[1] // W)[None, :]]
    e = (s != np.roll(s, 1, 1)) | (s != np.roll(s, 1, 0))
    w = np.clip(blur(e.astype(np.float32), 2.0) * 9.0, 0, 1)
    return n * (1 - w) + blur(n, 2.6) * 1.5 * w


def solve(potential, where, frac):
    """The shift that leaves `frac` of `where` above zero, by area."""
    v, a = potential[where], AREA[where]
    o = np.argsort(-v)
    c = np.cumsum(a[o]) / a.sum()
    return -float(v[o][min(len(o) - 1, np.searchsorted(c, frac))])


def land_share(land, ground):
    return AREA[land].sum() / AREA[ground].sum()


def reach(sea):
    """km of open water to the west and to the east of every sea cell."""
    out = []
    step = 2 * np.pi * 6371.0 / W * np.maximum(AREA, 0.02)
    for flip in (False, True):
        a = sea[:, ::-1] if flip else sea
        run = np.zeros((H, W), np.float32)
        r = np.full(H, 0.0, np.float32)
        for pas in range(2):
            for x in range(W):
                r = np.where(a[:, x], r + 1, 0)
                run[:, x] = r
        run = np.minimum(run, W)
        out.append((run[:, ::-1] if flip else run) * step)
    return out                       # west, east


def fields(age, rec):
    z = elevation(age)
    land = z >= 0
    # Antarctica ships as bedrock, a third of it below sea level: its ground counts as ground
    ground = land | ((-70 <= age <= 45) & (LA < -66) & (blur(z, .5) > -1000))
    cl = climate_at(age)
    snow = rec["snowball"]
    t0 = t_sea_level(LA, cl["temp"])
    P = crust_xyz(age)
    if snow > 0.004:
        wob = even(7.0 * noise(P, 5.0, 11) + 4.0 * noise(P, 11.0, 12), age)
        near = lambda d: np.exp(-(d / 6.0) ** 2)
        dl = rec["iceT"] - (t0 - np.clip(z, 0, None) * 0.0058)
        ds = rec["seaT"] - t0 + 7.0 * float(ss(0.5, 1.0, snow))      # a sea glacier closes over: the few leads are drawn
        return blur(dl + wob * near(dl), .5), blur(ds + wob * near(ds), .5), land, z, []
    fl, fs = knots(LAND_ICE, age), knots(SEA_ICE, age)
    lob = even(10.0 * noise(P, 5.5, 21) + 8.0 * noise(P, 12.0, 22) + 6.0 * noise(P, 26.0, 23) + 4.0 * noise(P, 55.0, 24), age)
    cen = centres_at(age)
    F = no_ice(t0, z, P, age).astype(np.float32)
    if age == 0:
        F = signed_km(present_mask()[0]) / 20.0      # 20 km a unit inside, 14 outside
        F = np.where(F > 0, F, F * 1.4) + 0.35        # a texel is wider than an icefield's half: give the narrow ones back
    elif fl > 0:
        zs = blur(np.clip(z, 0, None), 0.8)
        inland = blur(land.astype(np.float32), 4.0)      # snow has to reach it, cold has to hold it
        pot = -(t0 - zs * 0.0050) + 3.0 * ss(0.15, 0.75, inland)
        if cen:
            C = np.zeros((H, W))
            for _, lo, la, r, w in cen:
                X = XYZ
                if age > 100 and r <= 8:            # a small sheet's own lobes would drown in its steep dome: bend the dome
                    X = XYZ + np.radians(r) * .55 * np.stack([even(noise(P, 7.0, 51 + i) + .6 * noise(P, 16.0, 61 + i), age) for i in range(3)], -1)
                    X = X / np.linalg.norm(X, axis=-1, keepdims=True)
                d = np.degrees(np.arccos(np.clip(X @ CF.unit(lo, la), -1, 1)))
                C = np.maximum(C, w * np.exp(-(d / r) ** 2))
            pot = 0.30 * pot + (CENTRE_K + OFF_K) * C - OFF_K
        else:
            pot = pot + even(9.0 * noise(P, 3.2, 31), age)        # no named centres: a few domes where the noise puts them
        pot = blur(pot + lob, 0.35)
        F = pot + solve(pot, ground, fl * land_share(land, ground))
    S = no_ice(t0, np.minimum(z, 0), P, age).astype(np.float32)
    if fs > 0:
        sea = z < 0
        west, east = reach(sea)
        L = 1500.0
        cur = np.exp(-west / L) - np.exp(-east / L)      # land just upwind to the west: the cold side
        encl = np.exp(-west / 900.0) * np.exp(-east / 900.0)
        ab = np.abs(LA)
        cur = blur(cur * sea, 2.0) * ss(38, 52, ab) * (1 - ss(82, 89, ab))
        pot = -t0 + 5.5 * cur + 4.0 * blur(encl * sea, 1.5) + 10.0 * noise(XYZ, 3.1, 41) + 7.0 * noise(XYZ, 7.0, 42) + 4.0 * noise(XYZ, 17.0, 43)
        if age == 0:                                    # what the satellites see that a rule cannot
            for lo, la, r, k in ((25, 73, 14, -9.0), (0, 69, 12, -8.0), (-24, 71, 6, 7.0), (-60, 62, 9, 2.5), (-86, 60, 9, 3.5),
                                 (145, 57, 8, 2.0), (-40, -64, 16, 2.5), (-90, -66, 16, -2.0), (-170, 60, 8, 1.0), (55, 77, 7, 1.0)):
                d = np.degrees(np.arccos(np.clip(XYZ @ CF.unit(lo, la), -1, 1)))
                pot = pot + k * np.exp(-(d / r) ** 2)
        pot = blur(pot, 0.5)
        shelf = ss(-1000, -120, blur(z, .5))
        lo_, hi_ = -60.0, 60.0                          # the shallows answer to the land field, so solve on the mix
        for _ in range(30):
            k = 0.5 * (lo_ + hi_)
            mixd = (pot + k) * (1 - shelf) + np.maximum(F, pot + k - 3.0) * shelf
            f = AREA[sea & (mixd > 0)].sum() / AREA[sea].sum()
            lo_, hi_ = (k, hi_) if f < fs else (lo_, k)
        S = pot + k
    return F, S, ground, z, cen


def tile(a):
    """Within 7 of the edge as it is; past that drawn together, so the map still says how cold a place is
    far inside the ice and how warm far outside it: the order in which it freezes between two ages (3.39)."""
    b = np.abs(a)
    b = np.where(b > 7.0, 7.0 + 5.6 * (1.0 - np.exp(-(b - 7.0) / 20.0)), b)
    return np.clip(128.0 + CODE * np.sign(a) * b, 0, 255).astype(np.float32)


def no_ice(t0, z, P, age):
    """An ice-free world still has a coldest place, where the next ice would begin."""
    w = t0 - np.clip(z, 0, None) * 0.0058
    w = w - w.min() + even(5.0 * noise(P, 5.0, 11) + 3.0 * noise(P, 11.0, 12), age)
    return -(7.0 + 1.3 * np.clip(blur(w, 1.0), 0, None))


def main():
    man = json.load(open(os.path.join(FIELDS, "manifest.json")))
    only = {int(x) for x in sys.argv[sys.argv.index("--only") + 1].split(",")} if "--only" in sys.argv else None
    prev = sys.argv[sys.argv.index("--preview") + 1] if "--preview" in sys.argv else None
    memo = {}

    def get(i):
        if i not in memo:
            memo[i] = fields(int(man[i]["age"]), man[i])
        return memo[i]
    tot = 0
    part = [int(x) for x in sys.argv[sys.argv.index("--part") + 1].split("/")] if "--part" in sys.argv else [0, 1]
    for i, rec in enumerate(man):
        age = int(rec["age"])
        if (only and age not in only) or i % part[1] != part[0]:
            continue
        F, S, land, z, cen = get(i)
        if prev:
            os.makedirs(prev, exist_ok=True)
            shelf = ss(-1000, -120, z)
            mixd = np.where(land, F, S * (1 - shelf) + np.maximum(F, S - 3) * shelf)
            rgb = np.where(land[..., None], (150, 140, 110), (40, 70, 110)).astype(np.float32)
            rgb[mixd > 0] = (240, 245, 250)
            rgb[(mixd > 0) & ~land] = (170, 205, 225)
            Image.fromarray(rgb.astype(np.uint8)).save(os.path.join(prev, "ice_%04d.png" % age))
        else:
            a = np.concatenate([tile(F), tile(S)])
            p = os.path.join(FIELDS, CF.key_name(age) + "_i.webp")
            g = np.repeat(a[..., None], 3, 2)
            if age == 0:
                g[:H, :, 0] = g[:H, :, 1] = np.clip(g[:H, :, 0], 48, 208)       # room for blue either side
                g[:H, :, 2] = np.clip(g[:H, :, 0] + glacier_shift(*present_mask()) / SHIFT_M, 0, 255)
                present_ranges(g)
            Image.fromarray(np.clip(g + 0.5, 0, 255).astype(np.uint8)).save(p, "WEBP", quality=96 if age == 0 else 86, method=6)
            tot += os.path.getsize(p)
        lf = AREA[land & (F > 0)].sum() / AREA[z >= 0].sum()
        if i % 10 == 0 or only:
            print("%5d  land ice %5.1f%%  centres %s" % (age, 100 * lf, ", ".join("%s(%.0f,%.0f)" % c[:3] for c in cen)), flush=True)
        for k in list(memo):
            if k < i:
                del memo[k]
    print("%.1f MB" % (tot / 1e6))


if __name__ == "__main__":
    main()
