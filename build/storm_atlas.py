"""The storm atlas: real tropical cyclones for the cloud layer (3.30).

The first storms (3.29) were drawn from a formula and looked it: two smooth
arms and a round eye, the same at every size. Nothing here is drawn. Each cell
of web/imagery/storms.webp is one observed storm, cut from a full-disk scan of
NOAA's GOES imager near local noon and laid out on a north-up plane centred on
its eye: R is how much cloud (band 3, 0.86 um, where the sea is nearly black,
so cloud separates cleanly), G how high its tops stand (band 13, 10.3 um).
storms.json names every storm, its scan and its true width on the ground,
which the shader keeps: a compact storm stays compact beside a giant.

    python3 storm_atlas.py --fetch     # read the crops from NOAA's public
                                       # archive into build/cache/storms
    python3 storm_atlas.py             # build the atlas from the crops

The scans are read by range request, so only the blocks under a storm cross
the network. GOES data are a work of the US government, free to use.
"""
import json, os, sys, hashlib
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache", "storms")
OUT = os.path.join(HERE, "..", "web", "imagery")
BUCKET = "https://storage.googleapis.com/gcp-public-data-goes-%s/"
LIST = "https://storage.googleapis.com/storage/v1/b/gcp-public-data-goes-%s/o?prefix=%s&fields=items(name,size)"
CROP, CPX = 13.0, 1300          # half width in degrees and pixels of a saved crop
CELL, GRID = 512, 4

#    name, satellite, year/day/hour, first guess of the eye (lat, lon)
SCANS = [
    ("Dorian", "16", "2019/244/16", 26.5, -77.0), ("Florence", "16", "2018/255/16", 29.2, -70.7),
    ("Lorenzo", "16", "2019/271/15", 22.0, -45.0), ("Larry", "16", "2021/248/15", 21.0, -53.0),
    ("Sam", "16", "2021/269/15", 14.0, -50.2), ("Epsilon", "16", "2020/295/16", 30.2, -59.7),
    ("Paulette", "16", "2020/253/15", 19.5, -47.0), ("Teddy", "16", "2020/261/16", 19.5, -54.5),
    ("Lee", "16", "2023/255/16", 23.7, -66.3), ("Nigel", "16", "2023/262/15", 30.5, -54.5),
    ("Philippe", "16", "2023/270/15", 18.0, -53.5), ("Linda", "17", "2021/224/19", 17.0, -113.0),
    ("Genevieve", "17", "2020/231/18", 19.0, -108.5), ("Marie", "17", "2020/276/20", 17.5, -125.0),
    ("Kirk", "16", "2024/277/15", 20.5, -46.5), ("Douglas", "17", "2020/206/20", 16.5, -141.0),
    ("Fiona", "16", "2022/264/16", 25.0, -71.8), ("Kevin", "17", "2021/224/19", 23.6, -121.3),
    ("Rina", "16", "2023/270/15", 12.9, -44.4),
]


def plane(la0, lo0, half, n):
    """Latitude and longitude of a north-up azimuthal plane, half degrees each way."""
    v = np.radians((np.arange(n) + 0.5) / n * 2 - 1) * half
    x, y = np.meshgrid(v, -v)
    c = np.hypot(x, y) + 1e-12
    l0 = np.radians(la0)
    la = np.arcsin(np.cos(c) * np.sin(l0) + y * np.sin(c) * np.cos(l0) / c)
    lo = np.radians(lo0) + np.arctan2(x * np.sin(c), c * np.cos(l0) * np.cos(c) - y * np.sin(l0) * np.sin(c))
    return la, lo


def scan_angles(la, lo, p):
    """Geodetic position to the imager's fixed grid (GOES-R PUG vol. 3, 5.1.2.8.2)."""
    a, b = p["semi_major_axis"], p["semi_minor_axis"]
    H = p["perspective_point_height"] + a
    e2 = 1 - b * b / (a * a)
    phi = np.arctan(b * b / (a * a) * np.tan(la))
    rc = b / np.sqrt(1 - e2 * np.cos(phi) ** 2)
    dl = lo - np.radians(p["longitude_of_projection_origin"])
    sx = H - rc * np.cos(phi) * np.cos(dl)
    sy = -rc * np.cos(phi) * np.sin(dl)
    sz = rc * np.sin(phi)
    return np.arcsin(-sy / np.sqrt(sx * sx + sy * sy + sz * sz)), np.arctan(sz / sx)


def fetch_one(name, sat, when, la0, lo0):
    import h5py, fsspec, urllib.request
    from scipy.ndimage import map_coordinates
    out = os.path.join(CACHE, name + ".npz")
    if os.path.exists(out):
        return
    y, d, h = when.split("/")
    pre = "ABI-L2-CMIPF/%s/OR_ABI-L2-CMIPF-M" % when
    items = json.load(urllib.request.urlopen(LIST % (sat, pre)))["items"]
    la, lo = plane(la0, lo0, CROP, CPX)
    got, names, read = {}, [], 0
    for ch in ("03", "13"):
        nm = next(i["name"] for i in items if "C%s_" % ch in i["name"])
        names.append(nm.split("/")[-1])
        fs = fsspec.filesystem("http", client_kwargs={"trust_env": True})
        with fs.open(BUCKET % sat + nm, block_size=2 ** 20, cache_type="readahead") as fh, h5py.File(fh) as f:
            pr = {k: float(np.ravel(v)[0]) for k, v in f["goes_imager_projection"].attrs.items()
                  if np.ravel(v).dtype.kind == "f"}
            ax, ay = scan_angles(la, lo, pr)
            X, Y, V = f["x"], f["y"], f["CMI"]
            gi = lambda q, a: (a - float(np.ravel(q.attrs["add_offset"])[0])) / float(np.ravel(q.attrs["scale_factor"])[0])
            cx, cy = gi(X, ax) - float(X[0]), gi(Y, ay) - float(Y[0])
            i0, i1 = int(np.nanmin(cy)) - 2, int(np.nanmax(cy)) + 3
            j0, j1 = int(np.nanmin(cx)) - 2, int(np.nanmax(cx)) + 3
            raw = V[i0:i1, j0:j1].astype(float)
            raw[raw == float(np.ravel(V.attrs["_FillValue"])[0])] = np.nan
            val = raw * float(np.ravel(V.attrs["scale_factor"])[0]) + float(np.ravel(V.attrs["add_offset"])[0])
            val = np.where(np.isfinite(val), val, np.nanmedian(val))
            got[ch] = map_coordinates(val, [cy - i0, cx - j0], order=1, mode="nearest").astype("f4")
    os.makedirs(CACHE, exist_ok=True)
    np.savez_compressed(out, vis=got["03"], ir=got["13"], lat=la0, lon=lo0, files=names)
    print(name, names[0][20:42], "vis %.2f..%.2f" % (got["03"].min(), got["03"].max()),
          "ir %.0f..%.0f" % (got["13"].min(), got["13"].max()), flush=True)


# The sixteen that ship: the eye as found in the crop (degrees east and north
# of the guess) and the half width that holds the whole storm. Compact and
# giant, round and lopsided, with an eye and without, young and falling apart.
CELLS = {
    "Dorian": (0.1, 0.1, 7.5), "Philippe": (1.5, 0.0, 7.5), "Epsilon": (0.3, -0.9, 12.0), "Sam": (0.0, 0.0, 7.5),
    "Kirk": (0.5, 0.0, 12.0), "Nigel": (0.2, 0.0, 9.0), "Paulette": (0.6, 0.3, 9.0), "Genevieve": (0.2, -0.5, 7.5),
    "Lee": (0.1, 0.8, 9.0), "Kevin": (0.0, 0.0, 8.0), "Marie": (0.1, -0.7, 10.0), "Larry": (3.1, -1.4, 9.5),
    "Rina": (0.0, 0.0, 6.5), "Florence": (-0.7, 1.1, 10.0), "Douglas": (-2.1, 0.6, 9.0), "Fiona": (0.1, -0.1, 9.5),
}


def land(la, lo):
    """Today's land, a little widened, from the shipped elevation."""
    from scipy.ndimage import maximum_filter, gaussian_filter
    e = np.asarray(Image.open(os.path.join(HERE, "..", "web", "fields", "phan_0000_e.avif")))[..., 0] / 127.5 - 1
    m = gaussian_filter(maximum_filter((e > 0).astype("f4"), 3), 0.7)
    h, w = m.shape
    i = np.clip(((90 - np.degrees(la)) / 180 * h).astype(int), 0, h - 1)
    return m[i, ((np.degrees(lo) + 180) / 360 * w).astype(int) % w]


def cut(name, dx, dy, half, turn):
    """One cell: density and height, 512 square, north up, centred on the eye."""
    from scipy.ndimage import map_coordinates, gaussian_filter
    z = np.load(os.path.join(CACHE, name + ".npz"))
    k = CPX / (2 * CROP)
    v = ((np.arange(CELL) + 0.5) / CELL * 2 - 1) * half
    X, Y = np.meshgrid(v, -v)
    at = [(CROP - (Y + dy)) * k - 0.5, (X + dx + CROP) * k - 0.5]
    s = max(0.0, 0.5 * (2 * half / CELL * k - 1))
    pick = lambda a: map_coordinates(gaussian_filter(a, s) if s > 0.2 else a, at, order=1, mode="nearest")
    vis, ir = pick(z["vis"]), pick(z["ir"])
    lo, hi = np.percentile(vis, 2), np.percentile(vis, 99.7)
    a = np.clip((vis - lo - 0.02) / (hi - lo - 0.02), 0, 1) ** 0.85
    # ground is bright in this band too: over land only cold tops count as cloud
    la, lo_ = plane(float(z["lat"]), float(z["lon"]), CROP, CPX)
    a *= 1 - np.clip(pick(land(la, lo_)), 0, 1) * np.clip((ir - 255) / 25, 0, 1)
    # the shader turns R into depth 3.6 R^1.2 and depth into cover 1-exp(-depth):
    # store the R whose cover is the cloud as it was seen
    R = np.clip(-np.log(1 - 0.965 * a) / 3.6, 0, 1) ** (1 / 1.2)
    G = np.clip((296 - ir) / (296 - 198), 0, 1)
    return R, G, [str(f) for f in z["files"]]


def build():
    atlas = np.zeros((CELL * GRID, CELL * GRID, 3), "u1")
    meta = []
    for i, (name, (dx, dy, half)) in enumerate(CELLS.items()):
        R, G, files = cut(name, dx, dy, half, 1)
        r, c = divmod(i, GRID)
        box = np.s_[r * CELL:(r + 1) * CELL, c * CELL:(c + 1) * CELL]
        atlas[box + (0,)] = np.round(R * 255); atlas[box + (1,)] = np.round(G * 255)
        atlas[box + (2,)] = atlas[box + (0,)]
        s = next(q for q in SCANS if q[0] == name)
        meta.append(dict(name=name, satellite="GOES-" + s[1], scan=files, lat=round(s[3] + dy, 2),
                         lon=round(s[4] + dx / np.cos(np.radians(s[3])), 2), half_width_deg=half, turn=1 if s[3] > 0 else -1))
    out = os.path.join(OUT, "storms.webp")
    Image.fromarray(atlas).save(out, quality=88, method=6)
    b = open(out, "rb").read()
    json.dump(dict(title="Tropical cyclones seen by GOES", credit="NOAA GOES-R series ABI, processed from Level 2 cloud and moisture imagery",
                   source="https://registry.opendata.aws/noaa-goes/", asset="storms.webp", cell=CELL, grid=GRID,
                   bytes=len(b), sha256=hashlib.sha256(b).hexdigest(),
                   preparation="Each cell is one scan, laid north up on an azimuthal plane centred on the eye. R: cloud cover from "
                               "0.86 um reflectance; G: cloud-top height from 10.3 um brightness temperature. Nothing painted.",
                   runtime="Turned, stretched, mirrored for the southern hemisphere and scaled within narrow limits. Illustrative "
                           "weather, not a reconstruction of any storm.", storms=meta),
              open(os.path.join(OUT, "storms.json"), "w"), indent=1)
    print("storms: %d cells, %.2f MB" % (len(meta), len(b) / 1e6))


if __name__ == "__main__":
    bad = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--fetch",)]
    if bad:
        raise SystemExit("unknown option " + " ".join(bad))
    if "--fetch" in sys.argv:
        want = [a for a in sys.argv[1:] if not a.startswith("--")]
        for s in SCANS:
            if not want or s[0] in want:
                fetch_one(*s)
    else:
        build()
