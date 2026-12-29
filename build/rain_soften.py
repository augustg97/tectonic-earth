#!/usr/bin/env python3
"""Take the ruled lines out of the rainfall field (3.23).

The climate solve carries moisture along rows and columns of its grid, so the
dry shadow it leaves behind a range or a corner of coast is a BOX: at 20 Ma rain
over Russia stopped on a straight meridian at 58 E, at 320 Ma a strip a few
degrees wide ran due south from every highland, and the vegetation, which is
drawn from rain, copied the boxes as ruler-straight forest edges.

Real shadows fray. So away from high relief the field is read through a gentle
sideways wander (about 2.5 degrees over 20, 1 over 7), then averaged over the
land within ~130 km. Where the ground is steep the solve's own gradient is the
point of it and is kept. Sea cells are not touched, nor the present day, which
carries the observed climate; the strength ramps in over the first 15 Myr.

apply() is called by bake_rain.py and build_fields.export(). Run by hand it
softens the shipped fields in place, once each: web/rain_soft.json remembers
the files it wrote, so a second run changes nothing.

    python3 rain_soften.py [age ...]
"""
import hashlib, json, os, sys
import numpy as np
from PIL import Image
import rain_fill as RFILL
from scipy.ndimage import gaussian_filter1d, map_coordinates

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")
FIELDS = os.path.join(WEB, "fields")
MARK = os.path.join(WEB, "rain_soft.json")


def _wander(h, w, seed, wave_deg):
    """Unit-variance smooth noise on the sphere, wrapping in longitude."""
    rng = np.random.default_rng(seed)
    lon = np.radians((np.arange(w) + 0.5) / w * 360 - 180)[None, :]
    lat = np.radians(90 - (np.arange(h) + 0.5) / h * 180)[:, None]
    X = np.stack([np.cos(lat) * np.cos(lon), np.cos(lat) * np.sin(lon),
                  np.sin(lat) * np.ones_like(lon)], -1).astype(np.float32)
    out = np.zeros((h, w), np.float32); n = 28; k = 360.0 / wave_deg
    for _ in range(n):
        d = rng.normal(size=3); d /= np.linalg.norm(d)
        out += np.sin(X @ d.astype(np.float32) * np.float32(k * rng.uniform(0.6, 1.4))
                      + np.float32(rng.uniform(0, 2 * np.pi)))
    return out / np.sqrt(n / 2)


_W = {}
def _field(h, w):
    if (h, w) not in _W:
        _W[(h, w)] = [2.3 * _wander(h, w, 11 + i, 20.0) + 0.9 * _wander(h, w, 21 + i, 7.0) for i in (0, 1)]
    return _W[(h, w)]


def _blur(a, sig_deg):
    h, w = a.shape; s = sig_deg / 180.0 * h
    a = gaussian_filter1d(a, s, axis=0, mode="nearest")
    lat = np.radians(90 - (np.arange(h) + 0.5) / h * 180)
    f = np.fft.rfftfreq(w)
    sx = s / np.maximum(np.cos(lat), 0.12)
    return np.fft.irfft(np.fft.rfft(a, axis=1) * np.exp(-2 * (np.pi * f[None] * sx[:, None]) ** 2), w, axis=1)


def apply(rain, land, z, age):
    """rain 0..1 and land bool on one north-up grid; z metres, north-up, any size."""
    k = min(1.0, abs(age) / 15.0)
    if k <= 0:
        return rain
    h, w = rain.shape
    z = np.asarray(z, np.float32)
    if z.shape != (h, w):
        z = np.asarray(Image.fromarray(z).resize((w, h), Image.BILINEAR), np.float32)
    dn, de = _field(h, w)
    lat = np.radians(90 - (np.arange(h) + 0.5) / h * 180)[:, None]
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    ys = np.clip(y - dn / 180 * h, 0, h - 1)
    xs = (x + de / 360 * w / np.maximum(np.cos(lat), 0.2)) % w
    pad = lambda a: np.concatenate([a, a[:, :2]], 1)
    take = lambda a: map_coordinates(pad(a), [ys, xs], order=1, mode="nearest")
    L = land.astype(np.float32)
    # numerator and land weight wander together, so no sea value is drawn ashore
    num, den = take(rain * L), take(L)
    num = num + 0.15 * rain * L; den = den + 0.15 * L        # the cell's own value where the wander lands at sea
    soft = _blur(num, 1.2) / np.maximum(_blur(den, 1.2), 1e-4)
    zz = np.where(land, np.clip(z, 0, None), 0.0)
    rel = np.sqrt(np.maximum(_blur(zz * zz, 0.9) - _blur(zz, 0.9) ** 2, 0))
    keep = np.clip((rel - 180.0) / 420.0, 0, 1)
    W = k * (1 - 0.75 * keep * keep * (3 - 2 * keep)) * L
    return np.clip(rain + W * (soft - rain), 0, 1)


def _digest(p):
    return hashlib.md5(open(p, "rb").read()).hexdigest()


def _one(age):
    tag = "fut" if age < 0 else ("phan" if age <= 540 else "pre")
    p = os.path.join(FIELDS, "%s_%04d_r.webp" % (tag, abs(age)))
    r = np.asarray(Image.open(p).convert("RGB"))[..., 0] / 255.0
    e = Image.open(p.replace("_r.webp", "_e.avif")).convert("RGB").getchannel(0)
    v = np.asarray(e.resize((r.shape[1], r.shape[0]), Image.BILINEAR), np.float32) / 127.5 - 1
    z = np.sign(v) * v * v * 8000.0
    out = RFILL.apply(apply(r, z >= 0, z, age), z >= 0)    # the sea refilled from the softened land
    # build_fields._gray + _save at RAIN_Q, spelled out: importing it needs data/
    Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8)).convert("RGB").save(p, "WEBP", quality=90, method=6)
    return os.path.basename(p), _digest(p), float(np.abs(out - r)[z >= 0].mean() * 255)


if __name__ == "__main__":
    from concurrent.futures import ProcessPoolExecutor
    ages = [int(a) for a in sys.argv[1:]] or [a for a in range(-250, 1001, 5) if a]
    mark = json.load(open(MARK)) if os.path.exists(MARK) else {}
    todo = []
    for a in ages:
        tag = "fut" if a < 0 else ("phan" if a <= 540 else "pre")
        n = "%s_%04d_r.webp" % (tag, abs(a)); p = os.path.join(FIELDS, n)
        if os.path.exists(p) and mark.get(n) != _digest(p):
            todo.append(a)
    print("%d to soften, %d already done" % (len(todo), len(ages) - len(todo)), flush=True)
    with ProcessPoolExecutor(3) as ex:
        for i, (n, d, m) in enumerate(ex.map(_one, todo)):
            mark[n] = d
            if i % 25 == 0 or len(todo) < 12:
                print("  %s  mean change on land %.1f/255" % (n, m), flush=True)
                json.dump(mark, open(MARK, "w"), indent=0, sort_keys=True)
    json.dump(mark, open(MARK, "w"), indent=0, sort_keys=True)
