"""Six inland seas with their real footprints (3.25).

epeiric.carve() seeds a sea by blending the ground toward a shallow depth under
a set of round falloffs. A blend cannot wet ground much higher than the sea is
deep: at +250 m, a 110 m sea needs a weight above 0.69 before the first cell
goes under, so the Trans-Saharan Seaway came out as three ponds in the middles
of its circles, and nothing at all was authored for the Eromanga, the Turgai
Strait, Paleogene West Siberia, the Bitter Springs or the Nama. Their names
stood on dry ground.

These are drawn the other way round. Each sea is an OUTLINE in present-day
coordinates, the mapped extent of its marine beds, carried back on the crust it
lies on (crust_frame: the shipped plate raster and rotations, so this runs with
no data/ and no pyGPlates, the Precambrian included). Inside, the regional
height is taken out and replaced by a shallow floor; what is left of the relief
stays, damped, so there are shoals and islands where the ground stood higher.
The shore wanders by tens of kilometres on noise fixed to the crust, so it is
the same shore from one keyframe to the next.

    apply(Z, age)   Z metres, row 0 = north. Lowers ground, never raises it.

Called by build_fields, bake_relief, bake_rain, rebuild_phan_age and
rerender_ages wherever epeiric.carve() is (and for the Precambrian grids, which
carve() never saw). By hand it floods the shipped elevation, once per file
(web/inland_seas.json remembers which):

    python3 inland_seas.py [--jobs 4] [--check]

which also gives the land round each sea the rain the new water sends. Then
rederive_fields.py --ages ..., inland_seas.py --settle OLD_FIELDS [age ...], labels, sheets.

SOURCES for the extents and dates
  Eromanga       marine Rolling Downs Group: transgression earliest Aptian,
                 maximum flooding early late Albian (Toolebuc), open to the
                 ocean in the north over the Euroka Arch and joined to the
                 Surat over the Nebine Ridge; non-marine Winton Formation from
                 the Cenomanian.
  Trans-Saharan  O'Leary et al. 2019, Bull. AMNH 436: six transgressions over
                 ~50 Myr, about 50 m deep, Mali to the Iullemmeden.
  West Siberian  Akhmetiev et al. 2012, Geologica Acta 10: cut off from the
                 Arctic in the first half of the middle Eocene, drained with
                 the Turgai Strait about the Eocene-Oligocene boundary.
  Turgai         faunas cross it in the late Cenomanian-Turonian (Kosak et al.
                 2008) and it stays the link to Tethys until it drains.
  Bitter Springs Centralian Superbasin, ~2 million km2 (Walter et al. 1995;
                 NTGS Geology and mineral resources ch. 22). Its real way out
                 was the Adelaide Rift; the plate model has a continent against
                 that side of Australia, so the mouth is on the ocean it does
                 have, past the Georgina Basin.
  Nama           Zaris and Witputs sub-basins, 550-538 Ma, deepening to the
                 north-west and south-west, joined to the open ocean throughout.
"""
import functools
import hashlib
import json
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")
STATE = os.path.join(WEB, "inland_seas.json")
KM = 111.195
CELL = 8.0               # km, the present-day outline grid
RIM = 130.0              # km from dry ground to full sea floor
SHORE = 0.55             # weight at the outline: about where ground crosses zero
FAR = -9e3
# (wavelength km, wander km) of the shore
WANDER = ((620, 46), (300, 30), (150, 19), (75, 11), (38, 6))

# curve: (age, depth m, how far the shore stands outside the outline, km)
SEAS = {
    "Eromanga Sea": {
        "outline": [(137.5, -13.5), (141.0, -11.5), (142.6, -14.0), (143.2, -18.0),
                    (144.8, -21.0), (146.3, -23.8), (149.2, -25.6), (150.8, -27.6),
                    (149.6, -29.8), (145.5, -30.6), (141.5, -31.4), (138.2, -31.4),
                    (135.0, -30.6), (133.2, -28.6), (133.9, -26.6), (136.6, -25.0),
                    (138.0, -22.6), (139.4, -20.2), (138.6, -17.6), (136.4, -15.6)],
        "curve": [(96, 0, -260), (100, 40, -110), (105, 80, 20), (110, 70, -30),
                  (115, 75, 0), (120, 60, -40), (125, 40, -85), (128, 0, -300)]},
    "Trans-Saharan Sea": {
        "outline": [(4.4, 38.5), (9.8, 38.5), (8.6, 32.4), (5.0, 29.6), (2.8, 27.2),
                    (1.6, 24.6), (1.0, 22.0), (0.2, 19.6), (1.4, 17.6), (3.6, 17.8),
                    (5.6, 19.0), (7.4, 17.6), (8.0, 15.4), (8.0, 13.0), (6.2, 11.4),
                    (4.0, 10.8), (3.0, 12.2), (1.4, 14.2), (-0.8, 15.2), (-3.2, 15.8),
                    (-5.4, 17.0), (-5.8, 19.2), (-4.0, 21.4), (-2.6, 23.6),
                    (-2.0, 26.2), (-0.8, 28.8), (0.8, 31.2), (2.4, 33.4)],
        "curve": [(47, 0, -200), (50, 38, 0), (55, 45, 5), (60, 60, 20), (65, 50, 0),
                  (70, 60, 25), (75, 48, 0), (80, 36, -30), (85, 36, -30), (90, 60, 20),
                  (95, 66, 30), (100, 42, 0), (103, 0, -200)]},
    # Iullemmeden to Bornu and the Benue: the Cenomanian-Turonian through-way
    "Trans-Saharan Sea, east arm": {
        "outline": [(6.0, 16.8), (9.0, 15.9), (12.0, 16.8), (14.0, 15.4), (13.6, 12.8),
                    (10.5, 13.2), (7.5, 13.0), (6.0, 14.0)],
        "curve": [(86, 0, -160), (90, 50, 0), (95, 56, 0), (99, 0, -160)]},
    # the Maastrichtian Bida basin, down to the Gulf of Guinea
    "Trans-Saharan Sea, Bida arm": {
        "outline": [(3.6, 12.4), (6.0, 12.2), (7.2, 9.6), (7.6, 7.6), (7.2, 4.6),
                    (4.8, 4.6), (5.6, 7.8), (4.4, 9.8)],
        "curve": [(64, 0, -160), (70, 36, 0), (75, 30, -10), (78, 0, -160)]},
    "West Siberian Sea": {
        "outline": [(66.5, 68.0), (72.0, 69.0), (80.0, 68.5), (85.5, 66.5), (86.0, 62.0),
                    (86.5, 58.2), (83.5, 55.6), (78.5, 53.6), (73.5, 52.8), (69.0, 52.0),
                    (66.0, 50.5), (62.6, 51.5), (63.0, 54.5), (64.6, 57.5), (64.0, 60.5),
                    (63.2, 63.0), (65.2, 65.8)],
        "curve": [(32, 0, -300), (35, 34, -85), (40, 55, -35), (45, 70, 0), (50, 95, 25),
                  (55, 95, 25), (60, 80, 0), (65, 75, 0), (70, 85, 15), (75, 80, 10),
                  (90, 70, 0), (95, 60, -40), (100, 40, -90), (104, 0, -250)]},
    # the way to the Arctic, shut from the middle Eocene
    "West Siberian Sea, Kara gate": {
        "outline": [(66.0, 66.0), (83.0, 65.0), (86.0, 69.0), (84.0, 73.5), (75.0, 75.5),
                    (66.0, 73.5), (67.5, 70.0)],
        "curve": [(46, 0, -260), (50, 80, 0), (55, 85, 10), (60, 70, 0), (65, 65, 0),
                  (70, 75, 0), (75, 75, 0), (90, 70, 0), (97, 0, -200)]},
    "Turgai Strait": {
        "outline": [(62.0, 53.4), (67.0, 53.0), (66.4, 50.4), (65.6, 48.0), (66.6, 45.6),
                    (67.6, 42.6), (66.0, 39.6), (61.0, 37.6), (54.0, 37.4), (51.0, 40.0),
                    (51.0, 44.0), (54.0, 46.4), (58.4, 47.0), (61.2, 48.8), (61.6, 51.2)],
        "curve": [(32, 0, -260), (35, 34, -50), (40, 45, -10), (45, 55, 0), (50, 70, 15),
                  (55, 70, 15), (60, 55, 0), (65, 55, 0), (70, 65, 10), (75, 60, 0),
                  (90, 60, 0), (95, 50, 0), (99, 0, -200)]},
    # late Eocene: the plate model's own ground shuts this sea in on the west,
    # where it was open to the Black Sea side of Tethys
    "Turgai Strait, Caucasus gate": {
        "outline": [(41.5, 41.5), (43.5, 45.5), (48.0, 46.8), (53.5, 46.0), (54.0, 40.0),
                    (48.0, 40.0)],
        "curve": [(33, 0, -200), (35, 40, 0), (40, 45, 0), (43, 0, -200)]},
    "Bitter Springs Sea": {
        "outline": [(120.5, -24.0), (125.0, -21.6), (128.5, -19.6), (131.5, -20.8),
                    (135.0, -21.0), (135.0, -17.6), (134.0, -13.0), (142.5, -13.5), (142.0, -23.0),
                    (139.6, -26.0),
                    (141.4, -28.6), (146.0, -30.0), (148.0, -35.0), (141.0, -37.5),
                    (136.6, -34.6), (135.6, -30.6), (131.0, -30.2), (126.0, -30.0),
                    (122.4, -27.4)],
        "curve": [(778, 0, -260), (780, 26, -90), (785, 45, -20), (790, 52, 0),
                  (800, 55, 10), (805, 50, 0), (810, 34, -60), (813, 0, -260)]},
    "Nama Sea": {
        "outline": [(15.0, -22.4), (18.2, -22.4), (19.8, -24.4), (20.2, -27.0),
                    (19.8, -30.0), (19.2, -32.2), (16.6, -31.8), (14.0, -29.6),
                    (11.0, -28.4), (8.0, -26.6), (8.0, -22.0), (12.0, -21.4)],
        "curve": [(537, 0, -160), (540, 34, -10), (545, 48, 10), (550, 50, 10),
                  (555, 30, 0), (558, 0, -160)]},
    # at 540 the way out to the ocean crosses the Rio de la Plata side of the belt
    "Nama Sea, western mouth": {
        "outline": [(-50.0, -28.5), (-54.0, -28.5), (-60.0, -31.0), (-66.0, -34.0),
                    (-63.0, -39.5), (-55.0, -37.5), (-49.5, -33.5)],
        "curve": [(537, 0, -160), (540, 34, -10), (543, 0, -160)]},
}


def _at(curve, age):
    if age <= curve[0][0] or age >= curve[-1][0]:
        return 0.0, 0.0
    for p, q in zip(curve, curve[1:]):
        if p[0] <= age <= q[0]:
            t = (age - p[0]) / (q[0] - p[0])
            return p[1] + t * (q[1] - p[1]), p[2] + t * (q[2] - p[2])


def active(age):
    """[(name, depth, shift)] of the seas standing at this age."""
    if age < 0:
        return []
    return [(n,) + _at(s["curve"], age) for n, s in SEAS.items() if _at(s["curve"], age)[0] > 0]


def ages():
    """Every keyframe this module changes."""
    return [a for a in range(0, 1001, 5) if active(a)]


def _plane(lon, lat, c):
    """Azimuthal equidistant km about c."""
    la, lo = np.radians(lat), np.radians(np.asarray(lon) - c[0])
    p0 = math.radians(c[1])
    cosc = np.clip(math.sin(p0) * np.sin(la) + math.cos(p0) * np.cos(la) * np.cos(lo), -1, 1)
    a = np.arccos(cosc)
    k = np.where(a < 1e-9, 1.0, a / np.maximum(np.sin(a), 1e-12)) * 6371.0
    return (k * np.cos(la) * np.sin(lo),
            k * (math.cos(p0) * np.sin(la) - math.sin(p0) * np.cos(la) * np.cos(lo)))


@functools.lru_cache(None)
def _outline(name):
    """(centre, half-width km, field, wander): km inside the shore, on the plane."""
    from PIL import Image, ImageDraw
    from scipy.ndimage import distance_transform_edt, gaussian_filter
    pts = SEAS[name]["outline"]
    u = np.mean([(math.cos(math.radians(b)) * math.cos(math.radians(a)),
                  math.cos(math.radians(b)) * math.sin(math.radians(a)),
                  math.sin(math.radians(b))) for a, b in pts], 0)
    u /= np.linalg.norm(u)
    c = (math.degrees(math.atan2(u[1], u[0])), math.degrees(math.asin(u[2])))
    # edges follow the sphere closely enough at these spans once subdivided
    dense = []
    for p, q in zip(pts, pts[1:] + pts[:1]):
        for t in np.linspace(0, 1, 24, endpoint=False):
            dense.append((p[0] + t * (q[0] - p[0]), p[1] + t * (q[1] - p[1])))
    x, y = _plane([d[0] for d in dense], [d[1] for d in dense], c)
    half = float(max(np.abs(x).max(), np.abs(y).max())) + 420.0
    n = int(2 * half / CELL)
    im = Image.new("L", (n, n), 0)
    ImageDraw.Draw(im).polygon([((a + half) / CELL, (half - b) / CELL)
                                for a, b in zip(x, y)], fill=1)
    m = np.asarray(im) > 0
    d = np.where(m, distance_transform_edt(m), -distance_transform_edt(~m)) * CELL
    d = gaussian_filter(d, 30.0 / CELL)
    wander = np.zeros((n, n))
    rng = np.random.default_rng(int(hashlib.md5(name.encode()).hexdigest()[:8], 16))
    for wl, amp in WANDER:
        g = gaussian_filter(rng.standard_normal((n, n)), wl / 4.4 / CELL, mode="wrap")
        wander = wander + g / g.std() * amp
    return c, half, (d + wander).astype(np.float32), wander.astype(np.float32)


def _inside(name, lon, lat):
    from scipy.ndimage import map_coordinates
    c, half, d, wander = _outline(name)
    x, y = _plane(lon, lat, c)
    at = [(half - y) / CELL - 0.5, (x + half) / CELL - 0.5]
    # the far side of the plane folds back; anything past the grid is outside
    return (map_coordinates(d, at, order=1, mode="constant", cval=FAR),
            map_coordinates(wander, at, order=1, mode="nearest"))


def weight(shape, age):
    """(w, depth): 0..1 how far each cell is sea floor, and the floor's depth."""
    import crust_frame as CF
    from scipy.ndimage import distance_transform_edt, gaussian_filter
    H, W = shape
    w, dep = np.zeros(shape, np.float32), np.zeros(shape, np.float32)
    on = active(age)
    if not on:
        return w, dep
    slots, M = CF._slots(age), CF._mats(age)
    lon = (np.arange(W) + 0.5) / W * 360.0 - 180.0
    lat = 90.0 - (np.arange(H) + 0.5) / H * 180.0
    yi = np.minimum((np.arange(H) + 0.5) * slots.shape[0] / H, slots.shape[0] - 1).astype(int)
    xi = np.minimum((np.arange(W) + 0.5) * slots.shape[1] / W, slots.shape[1] - 1).astype(int)
    S = slots[yi][:, xi]
    D, wan = np.full(shape, FAR, np.float32), np.zeros(shape, np.float32)
    for name, depth, shift in on:
        c, half = _outline(name)[:2]
        reach = half * 1.45 / 6371.0
        far = CF.unit(*c)
        for k in np.unique(slots):
            # the sea's centre on this plate: skip plates nowhere near it
            q = M[k].T @ far
            la0 = math.degrees(math.asin(np.clip(q[2], -1, 1)))
            rows = np.nonzero(np.abs(lat - la0) <= math.degrees(reach))[0]
            if not len(rows):
                continue
            a, b = rows[0], rows[-1] + 1
            jj, ii = np.nonzero(S[a:b] == k)
            if not len(jj):
                continue
            u = CF.unit(lon[ii], lat[a + jj])
            near = u @ q > math.cos(min(reach, 3.0))
            if not near.any():
                continue
            jj, ii, u = jj[near] + a, ii[near], u[near]
            v = u @ M[k].T
            d, n = _inside(name, np.degrees(np.arctan2(v[:, 1], v[:, 0])),
                           np.degrees(np.arcsin(np.clip(v[:, 2], -1, 1))))
            d = d + shift
            up = d > D[jj, ii]
            D[jj[up], ii[up]], wan[jj[up], ii[up]] = d[up], n[up]
            dep[jj[up], ii[up]] = depth
    out = -SHORE * RIM                           # where the weight reaches zero
    rows = np.nonzero((D > out).any(1))[0]
    if not len(rows):
        return w, dep
    # A SEAM CUTS THE FOOTPRINT where the plate next door carries other crust.
    # Left alone that is a cliff along the plate boundary; the shore stands off
    # it by the same rim, and wanders, as everywhere else.
    a, b = max(0, rows[0] - 4), min(H, rows[-1] + 5)
    cut = D[a:b] <= out
    ky = math.radians(180.0 / H) * 6371.0
    kx = ky * float(np.cos(np.radians(lat[a:b])).mean())
    turn = W // 2 - int(np.median(np.nonzero(~cut)[1]))      # clear of the antimeridian
    seam = _seam(D[a:b], out)
    if seam.any():
        Es = np.roll(distance_transform_edt(np.roll(~seam, turn, 1), sampling=(ky, kx)), -turn, 1)
        lim = Es + out - 1.1 * np.abs(wan[a:b])
        D[a:b] = np.minimum(D[a:b], lim)
    t = np.clip(D / RIM + SHORE, 0.0, 1.0)
    w = (t * t * (3 - 2 * t)).astype(np.float32)
    dep = dep * (0.62 + 0.38 * np.clip(D / 320.0, 0.0, 1.0))
    s = 0.9 * W / 4096.0
    if s > 0.3:
        w = gaussian_filter(w, (s, s), mode=("nearest", "wrap"))
    return w, dep.astype(np.float32)


def _seam(D, out):
    """Dry cells touching the footprint where it is cut (a jump of > 180 km)."""
    m = np.zeros(D.shape, bool)
    for ax, st in ((0, 1), (0, -1), (1, 1), (1, -1)):
        q = np.roll(D, st, ax)
        if ax == 0:
            q[0 if st == 1 else -1] = D[0 if st == 1 else -1]
        m |= (D <= out) & (q - D > 180.0)
    return m


def apply(Z, age, verbose=False):
    """Flood the seas of this age into Z (metres, row 0 = north)."""
    if not active(age):
        return Z
    from scipy.ndimage import gaussian_filter
    H, W = Z.shape
    w, dep = weight(Z.shape, age)
    rows = np.nonzero(w.max(1) > 0)[0]
    if not len(rows):
        return Z
    pad = int(8 * H / 180)
    a, b = max(0, rows[0] - pad), min(H, rows[-1] + pad)
    z = np.asarray(Z[a:b], np.float32)
    lat = np.radians(90.0 - (np.arange(a, b) + 0.5) / H * 180.0)
    # regional height and local relief, ocean and peaks held out of the mean
    c = np.clip(z, -150.0, 2500.0)
    sy = 1.6 * H / 180.0
    # one x radius for the band is enough: the seas span < 40 degrees of latitude
    wr = w[a:b].max(1)
    sx = sy / max(0.3, float((np.cos(lat) * wr).sum() / wr.sum()))
    blur = lambda q: gaussian_filter(q, (sy, sx), mode=("nearest", "wrap"))
    mean = blur(c)
    rel = c - mean
    std = np.sqrt(np.maximum(blur(rel * rel), 1.0))
    d = dep[a:b]
    # Damp big relief to the sea's own scale, and lose its ridges first: a range
    # one or two cells wide came through as ruled strings of islets.
    fine = gaussian_filter(rel, (0.45 * H / 180.0, 0.45 * H / 180.0 * sx / sy), mode=("nearest", "wrap"))
    rough = np.clip((std - 60.0) / 90.0, 0.0, 1.0)
    rel = rel * (1 - rough) + fine * rough
    keep = np.minimum(0.5, 0.55 * d / std)
    floor = np.clip(-d + keep * rel, -2.4 * d, 30.0)
    ww = w[a:b]
    out = np.where(ww > 0, np.minimum(z, (1 - ww) * z + ww * floor), z)
    if verbose:
        area = np.cos(lat)[:, None] * ((out < 0) & (z >= 0))
        km2 = area.sum() * (math.radians(180.0 / H) * 6371.0) * (math.radians(360.0 / W) * 6371.0)
        print("  %4d Ma: %.2f million km2 newly under water (%s)"
              % (age, km2 / 1e6, ", ".join(n for n, _, _ in active(age))), flush=True)
    R = np.array(Z, np.float32)
    R[a:b] = out
    return R
# ---- the shipped fields --------------------------------------------------
def _digest(p):
    return hashlib.md5(open(p, "rb").read()).hexdigest()


def _stem(age):
    return "%s_%04d" % ("phan" if age <= 540 else "pre", age)


def _read(p):
    from PIL import Image
    v = np.asarray(Image.open(p).convert("RGB"), np.float32)[..., 0] / 127.5 - 1.0
    return np.sign(v) * v * v * 8000.0


def _flood_one(age, ground=None):
    """Flood one shipped _e, and give the land round it the rain the new water
    sends: the climate solve run on the ground before and after, and only the
    difference added, so the shipped field's anchoring and softening stand."""
    from PIL import Image
    from scipy.ndimage import gaussian_filter
    import rain_anchor as RA
    import rain_fill as RFILL
    from render import compute_fields
    F = os.path.join(WEB, "fields", _stem(age))
    ep, rp = F + "_e.avif", F + "_r.webp"
    Z = _read(ep)
    out = (ground or apply)(Z, age, verbose=True)
    # build_fields._gray + _save at ELEV_Q, spelled out: importing it needs data/
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    Image.fromarray((np.clip(e, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGB").save(
        ep, "AVIF", quality=90, speed=6)
    # both solves on the decoded files, so the codec cancels too
    new = _read(ep)
    r = np.asarray(Image.open(rp).convert("RGB"), np.float32)[..., 0] / 255.0
    h, w = r.shape

    def solve(q):
        zc, _, rf, _, _ = compute_fields(q[::-1], age, 512, 1024)
        rf = RFILL.apply(rf, zc >= 0)
        return np.asarray(Image.fromarray(np.asarray(rf, np.float32)).resize((w, h), Image.BILINEAR))
    dr = (solve(new) - solve(Z)) / 1.3
    s = 1.5 * h / 180.0                          # the solve's dry shadows are boxes
    dr = gaussian_filter(dr, (s, s), mode=("nearest", "wrap"))
    land = RA.land_mask(new, h, w)
    r2 = RFILL.apply(np.clip(r + dr, 0, 1), land)
    Image.fromarray((np.clip(r2, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGB").save(
        rp, "WEBP", quality=90, method=6)
    return age, _digest(ep), _digest(rp), float(dr[land].min()), float(dr[land].max())


def settle(old, only=None, both=False):
    """After rederive_fields.py: outside ~6 degrees of the new water put the
    shipped _d, _w and _f back (old: a folder with the fields from before).
    Every one of them reads the re-encoded _e, and a code step there flips a
    pond or a rivulet on the far side of the world. both: near new land too."""
    from PIL import Image
    from scipy.ndimage import gaussian_filter
    F = os.path.join(WEB, "fields")
    for age in only or ages():
        st = _stem(age)
        was, now = _read(os.path.join(old, st + "_e.avif")), _read(os.path.join(F, st + "_e.avif"))
        q = (was > 8.0) & (now < -8.0)
        if both:
            q |= (was < -8.0) & (now > 8.0)
            q |= (now > 0) & (np.abs(now - was) > np.maximum(25.0, 0.3 * was))      # new hills
        q = q[::4, ::4].astype(np.float32)
        q = gaussian_filter(q, 1.0, mode=("nearest", "wrap")) > 0.25       # not the codec's specks
        near = np.zeros(q.shape, bool)
        lat = 90.0 - (np.arange(q.shape[0]) + 0.5) / q.shape[0] * 180.0
        cell = 180.0 / q.shape[0]
        jj, ii = np.nonzero(q)
        for j in np.unique(jj):                    # a 6-degree cap drawn per source row
            row = q[j]
            for k in range(max(0, j - int(6 / cell)), min(len(lat), j + int(6 / cell) + 1)):
                half = math.sqrt(max(0.0, 36.0 - (lat[k] - lat[j]) ** 2))
                n = int(min(180.0, half / max(0.05, math.cos(math.radians(lat[k])))) / cell)
                c = np.cumsum(np.concatenate([row[-n:], row, row[:n]]) if n else row)
                c = np.concatenate([[0], c])
                near[k] |= (c[2 * n + 1:] - c[:-2 * n - 1]) > 0
        for kind, how in (("d", dict(quality=92)), ("w", dict(lossless=True, exact=True)),
                          ("f", dict(lossless=True, exact=True))):
            p = os.path.join(F, "%s_%s.webp" % (st, kind))
            o, n = Image.open(os.path.join(old, "%s_%s.webp" % (st, kind))), Image.open(p)
            A, B = np.asarray(o), np.asarray(n)[..., :np.asarray(o).shape[2]]
            m = np.asarray(Image.fromarray(near).resize((A.shape[1], A.shape[0]), Image.NEAREST))
            Image.fromarray(np.where(m[..., None], B, A)).save(p, "WEBP", method=6, **how)
        print("  %4d Ma  %.1f%% of the grid re-derived" % (age, near.mean() * 100), flush=True)


def main():
    from concurrent.futures import ProcessPoolExecutor
    if "--settle" in sys.argv:
        i = sys.argv.index("--settle")
        return settle(sys.argv[i + 1], [int(a) for a in sys.argv[i + 2:]])
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    todo = [a for a in ages()
            if mark.get(_stem(a)) != _digest(os.path.join(WEB, "fields", _stem(a) + "_e.avif"))]
    print("%d keyframes to flood, %d already done" % (len(todo), len(ages()) - len(todo)), flush=True)
    if "--check" in sys.argv:
        return 1 if todo else 0
    jobs = int(sys.argv[sys.argv.index("--jobs") + 1]) if "--jobs" in sys.argv else 3
    softp = os.path.join(WEB, "rain_soft.json")
    soft = json.load(open(softp)) if os.path.exists(softp) else {}
    with ProcessPoolExecutor(jobs) as ex:
        for a, e, r, lo, hi in ex.map(_flood_one, todo):
            mark[_stem(a)] = e
            soft[_stem(a) + "_r.webp"] = r       # already soft: rain_soften leaves it be
            print("  %4d Ma  rain on land %+.2f .. %+.2f" % (a, lo, hi), flush=True)
            json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
            json.dump(soft, open(softp, "w"), indent=0, sort_keys=True)
    print("next: python3 rederive_fields.py --ages " + ",".join(map(str, todo)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
