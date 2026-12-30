"""Bake the PRESENT-day lake field from real lake outlines (Natural Earth 10m).

For deep time and the future the lakes are modelled (bake_lakes.py's water
balance), because there is no map of a world that no longer exists. But TODAY we
know exactly where the lakes are and what they look like -- so the present frame
(phan_0000) uses the real polygons: the Great Lakes and Baikal render as their
true selves, and the set is the real one, not an over-produced estimate.

Only lakes large enough to read at the 20 km grid are kept, so the map is the
handful of genuine lakes rather than every pond. Depth is distance-to-shore
(deep in the middle) with a boost for the famously deep rift/craton lakes, and
ships in the same sqrt-encoded `_w` field the shader already samples.

    ../venv/bin/python bake_present_lakes.py
"""
import os, json
import numpy as np
from PIL import Image, ImageDraw
from scipy.ndimage import distance_transform_edt

FIELDS = os.path.join(os.path.dirname(__file__), "..", "web", "fields")
LAKES = os.path.join(os.path.dirname(__file__), "..", "data", "ne_10m_lakes.geojson")
# The present lake field is baked at DOUBLE the elevation grid so real coastlines
# (Great Lakes, Baikal) come out crisp, not gridded. The shader samples it exactly
# like any _w field; only this frame carries the extra detail.
W, H = 4096, 2048
DMAX = 2600.0            # must match bake_lakes.DMAX / shader LAKE_DMAX
PX_DEPTH = 27.5          # metres of depth per pixel of distance from shore (~10 km/px)
DEPTH_CAP = 900.0
MIN_PX = 6             # keep only genuine, readable lakes (~130 worldwide)
# Famously deep lakes: give them a darker, deeper reading than distance alone.
DEEP_NAMED = {"Lake Baikal": 3.0, "Lake Tanganyika": 2.6, "Lake Malawi": 2.4,
              "Lake Nyasa": 2.4, "Issyk Kul": 1.8, "Lake Tahoe": 2.0,
              "Crater Lake": 2.5, "Great Slave Lake": 1.6, "Lake Toba": 2.2}

# Most of the world's large lakes are HOLOCENE: they sit in basins scoured or
# dammed by the last ice sheets and are ~14,000 years old. The Great Lakes are
# the obvious case, and showing them in the Pliocene -- or several million years
# into the future -- is simply wrong. They are baked into a separate file so the
# app can draw them only within the window they actually occupy.
#
# The test is whether the lake lies inside the Last Glacial Maximum ice
# footprint. Margins are approximate but the distinction is not subtle: the
# Laurentide reached the Ohio valley, the Fennoscandian sheet northern Germany,
# while Siberia east of the Urals was largely ice-free.
LGM_MARGIN = [  # (lon_min, lon_max, lat_min)  -- north of lat_min was ice
    (-170, -55, 41.0),     # Laurentide + Cordilleran
    (-55, -10, 60.0),      # Greenland / Iceland margin
    (-12, 42, 51.0),       # Fennoscandian, reaching northern Germany and Poland
    (42, 120, 66.0),       # Barents-Kara; western Siberia only in the far north
    (120, 180, 70.0),      # eastern Siberia was largely unglaciated
]
# Tectonic, rift and caldera lakes that predate the glaciations and must stay in
# the long-lived field even if they fall inside a margin box.
ANCIENT_NAMES = ("baikal", "tanganyika", "malawi", "nyasa", "victoria",
                 "turkana", "albert", "edward", "kivu", "issyk", "caspian",
                 "aral", "titicaca", "ohrid", "prespa", "biwa", "tahoe",
                 "khanka", "zaysan", "balkhash", "nicaragua", "maracaibo",
                 "chad", "eyre", "poopo", "van ", "urmia")


def is_holocene(name, lon, lat):
    """Was this lake made by the last ice sheets?"""
    n = (name or "").lower()
    if any(a in n for a in ANCIENT_NAMES):
        return False
    for lo, hi, lat_min in LGM_MARGIN:
        if lo <= lon <= hi and lat >= lat_min:
            return True
    if -80 <= lon <= -62 and lat <= -38:       # Patagonian ice field
        return True
    return False


def enc_depth(d):
    return np.clip(np.sqrt(np.clip(d / DMAX, 0.0, 1.0)), 0.0, 1.0)


def rings_to_px(ring):
    return [((lon + 180.0) / 360.0 * W, (90.0 - lat) / 180.0 * H) for lon, lat in ring]


def polys_of(geom):
    """Yield polygons (each a list of rings) from Polygon / MultiPolygon."""
    if geom["type"] == "Polygon":
        yield geom["coordinates"]
    elif geom["type"] == "MultiPolygon":
        for p in geom["coordinates"]:
            yield p


def rasterize(rings_list):
    """Filled mask for one lake (exterior rings minus holes)."""
    im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(im)
    for poly in rings_list:                       # list of rings
        d.polygon(rings_to_px(poly[0]), fill=1)   # exterior
        for hole in poly[1:]:
            d.polygon(rings_to_px(hole), fill=0)  # islands
    return np.asarray(im, np.uint8)


def _encode(mask, deep):
    edt = distance_transform_edt(mask)
    depth = np.clip(edt * PX_DEPTH * deep, 0.0, DEPTH_CAP)
    depth[mask == 0] = 0.0
    return (enc_depth(depth) * 255.0 + 0.5).astype(np.uint8), depth


LAND110 = os.path.join(os.path.dirname(__file__), "..", "data", "ne_110m_land.geojson")


def caspian_ring():
    """The Caspian's shoreline: Natural Earth files it as a SEA, so it is not in
    the lakes set at all, and the 0 Ma PaleoDEM draws its basin as dry land at
    exactly 0 m -- the largest lake on Earth was simply missing from the
    present day (3.17). Its outline is the one interior ring of the 110m land
    polygons; Chaikin-smoothed so a 52-point outline does not draw straight
    100 km edges."""
    d = json.load(open(LAND110))
    best = None
    for f in d["features"]:
        g = f["geometry"]
        for poly in (g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]):
            for ring in poly[1:]:
                xs = [p[0] for p in ring]
                ys = [p[1] for p in ring]
                cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
                if 45.0 < cx < 56.0 and 36.0 < cy < 48.0:
                    best = ring
    if best is None:
        return None
    pts = [tuple(p) for p in best]
    for _ in range(3):
        out = []
        for i in range(len(pts) - 1):
            (x0, y0), (x1, y1) = pts[i], pts[i + 1]
            out += [(0.75 * x0 + 0.25 * x1, 0.75 * y0 + 0.25 * y1),
                    (0.25 * x0 + 0.75 * x1, 0.25 * y0 + 0.75 * y1)]
        out.append(out[0])
        pts = out
    return pts


def caspian_depth(mask):
    """Depth by basin: the North Caspian a shelf a few metres deep, the Middle
    basin down to ~750 m in the Derbent Depression, the Apsheron sill, and the
    South basin to ~1,000 m -- limited near every shore by a slope."""
    lat = 90.0 - (np.arange(H) + 0.5) / H * 180.0
    L = np.repeat(lat[:, None], W, 1)
    cap = np.where(L >= 45.0, 8.0,
          np.where(L >= 44.0, 8.0 + (45.0 - L) * 142.0,
          np.where(L >= 41.2, 150.0 + 600.0 * np.exp(-((L - 42.4) / 0.9) ** 2),
          np.where(L >= 40.6, 200.0,
                   200.0 + 800.0 * np.clip((40.6 - L) / 1.5, 0.0, 1.0)))))
    edt = distance_transform_edt(mask)
    return np.where(mask > 0, np.minimum(cap, edt * 60.0), 0.0)


def main():
    feats = json.load(open(LAKES))["features"]
    mask = np.zeros((H, W), np.uint8)          # every lake
    old = np.zeros((H, W), np.uint8)           # only the long-lived ones
    deep = np.ones((H, W), np.float32)
    kept = young = 0
    for f in feats:
        name = f["properties"].get("name")
        polys = list(polys_of(f["geometry"]))
        m = rasterize(polys)
        if m.sum() < MIN_PX:
            continue
        kept += 1
        mask |= m
        if name in DEEP_NAMED:
            deep[m > 0] = DEEP_NAMED[name]
        ys, xs = np.nonzero(m)
        lon = xs.mean() / W * 360.0 - 180.0
        lat = 90.0 - ys.mean() / H * 180.0
        if is_holocene(name, lon, lat):
            young += 1
        else:
            old |= m
    enc, depth = _encode(mask, deep)
    enc_old, _ = _encode(old, deep)
    ring = caspian_ring()
    if ring is not None:
        cm = rasterize([[ring]])
        cd = caspian_depth(cm)
        cenc = (enc_depth(cd) * 255.0 + 0.5).astype(np.uint8)
        enc = np.where(cm > 0, np.maximum(enc, cenc), enc)
        enc_old = np.where(cm > 0, np.maximum(enc_old, cenc), enc_old)
        depth = np.where(cm > 0, np.maximum(depth, cd), depth)
        mask = mask | cm
        kept += 1
        print(f"  the Caspian added from the 110m land ring: {int(cm.sum())} px, max {cd.max():.0f} m")
    # RGB, as bake_lakes writes: a grayscale file decodes with G == R, and G is
    # the DRY-BASIN mask -- every present-day lake read its own depth as salt
    # flat (up to 0.42) until 3.17. G carries no dry basin today; B is the shelf break.
    import shelf_edge as _SE
    from fieldpack import dec_elev
    try:
        import pillow_avif  # noqa: F401
    except ImportError:
        pass
    ez = Image.open(os.path.join(FIELDS, "phan_0000_e.avif")).convert("RGB").resize((W, H), Image.BILINEAR)
    shelf = _SE.channel(dec_elev(np.asarray(ez)[..., 0].astype(np.float32) / 255.0), 0.5)
    # G is the coast as a signed distance (coast_edge.py, 3.20); no dry basin today.
    import coast_edge as _CE
    coast = _CE.channel(_CE.read_Z(os.path.join(FIELDS, "phan_0000_e.avif")), None, enc.shape)
    Image.fromarray(np.dstack([enc, coast, shelf])).save(
        os.path.join(FIELDS, "phan_0000_w.webp"), "WEBP", lossless=True, method=6)
    Image.fromarray(np.dstack([enc_old, coast, shelf])).save(
        os.path.join(FIELDS, "phan_0000_wold.webp"), "WEBP", lossless=True, method=6)
    # A is the drowned valleys' guide (drown_guide.py, 3.22)
    import drown_guide as _DG
    for n in ("phan_0000_w.webp", "phan_0000_wold.webp"):
        _DG.bake_file(os.path.join(FIELDS, n))
    print(f"present: {kept} real lakes rasterized  max depth {depth.max():.0f} m  "
          f"cover {100.0*(mask>0).mean():.2f}% of grid  -> phan_0000_w.webp")
    print(f"  of which {young} are Holocene/glacial and are held back to the "
          f"present window; {kept-young} long-lived -> phan_0000_wold.webp")


if __name__ == "__main__":
    main()
