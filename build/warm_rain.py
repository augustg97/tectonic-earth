"""Rain where a warm world has it: the polar lands, and the future's middle
latitudes (3.29).

    python warm_rain.py [age ...]

The rainfall solve hands moisture outward from the equator and arrives at 60
degrees nearly empty, whatever the climate. That is right for an icehouse, whose
poles are deserts, and wrong for a hothouse: warm air carries water all the way.
Sediment from 82 S at 92-83 Ma holds a temperate rainforest with about 1,120 mm
of rain a year (Klages et al. 2020, Nature 580), and the map had 100 mm there.
So the warmer an age, the more its polar lands are brought up to a wet coast and
a drier interior, on top of whatever the solve gave them, never below it.

The future lost its green for the same reason: the globe warms by 3 to 10 C and
the same rain falls on it, so evaporation wins everywhere at once. Rainfall
rises about 2-3% a degree globally and more in the storm tracks. The great
interior desert of the last supercontinent stays (Farnsworth et al. 2023).

Marked in warm_rain.json by the digest of the file it wrote; runs after
rain_soften.py. Then rederive the rivers and the drainage for the ages it names.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

import crust_frame as CF
import rain_fill as RFILL
import rain_soften as RS

HERE = os.path.dirname(os.path.abspath(__file__))
FIELDS = os.path.join(HERE, "..", "web", "fields")
MARK = os.path.join(HERE, "warm_rain.json")
MM = 0.17 / 1000.0                    # the field's value per mm a year, from today's tropics


def ramp(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def apply(r, land, age, gmst):
    from scipy.ndimage import distance_transform_edt
    h, w = r.shape
    lat = np.abs(90 - (np.arange(h) + .5) / h * 180)[:, None]
    warm = float(ramp(gmst, 18.0, 27.0))
    # km from the sea, near enough: cells, with the longitude squeeze taken at this latitude
    cell = 20015.0 / h
    d = distance_transform_edt(np.concatenate([land] * 3, 1))[:, w:2 * w] * cell * np.sqrt(np.maximum(np.cos(np.radians(lat)), .15))
    n = RS._wander(h, w, 71, 26.0) * .5 + RS._wander(h, w, 72, 9.0) * .3
    tex = np.clip(1.0 - .62 * ramp(d + 170 * n, 250, 1700) + .13 * n, .15, 1.25)
    target = (1150 * MM) * tex
    k = warm * ramp(lat + 3.0 * n, 47, 64)
    out = r + k * np.maximum(target - r * .5, 0) * .9
    if age < 0:
        g = float(ramp(-age, 0, 30) * (1 - .55 * ramp(-age, 140, 250)))
        band = ramp(lat + 4 * n, 30, 44) * (1 - ramp(lat, 60, 72))
        wet = 1 - .5 * ramp(d + 200 * n, 700, 2600)
        out = out * (1 + .45 * g * band) + g * band * wet * 260 * MM
    return np.clip(np.where(land, out, r), 0, 1)


def _one(a):
    tl = {t["age"]: t for t in json.load(open(os.path.join(HERE, "..", "web", "timeline.json")))}
    p = os.path.join(FIELDS, CF.key_name(a) + "_r.webp")
    r = np.asarray(Image.open(p).convert("RGB"))[..., 0] / 255.0
    e = Image.open(p.replace("_r.webp", "_e.avif")).convert("RGB").getchannel(0)
    land = np.asarray(e.resize((r.shape[1], r.shape[0]), Image.BILINEAR)) >= 128
    out = apply(r, land, a, tl[a]["gmst"])
    if np.abs(out - r)[land].max(initial=0) * 255 < 1:
        return CF.key_name(a), RS._digest(p), 0.0
    out = RFILL.apply(out, land)
    Image.fromarray((np.clip(out, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "WEBP", quality=90, method=6)
    la = np.abs(90 - (np.arange(r.shape[0]) + .5) / r.shape[0] * 180)
    m = land & (la > 60)[:, None]
    return CF.key_name(a), RS._digest(p), float((out - r)[m].mean() / MM) if m.any() else 0.0


def main():
    from concurrent.futures import ProcessPoolExecutor
    ages = [int(a) for a in sys.argv[1:]] or [a for a in range(-250, 481, 5) if a < 0 or a >= 25]
    mark = json.load(open(MARK)) if os.path.exists(MARK) else {}
    todo = [a for a in ages if mark.get(CF.key_name(a)) != RS._digest(os.path.join(FIELDS, CF.key_name(a) + "_r.webp"))]
    with ProcessPoolExecutor(2) as ex:
        for n, d, m in ex.map(_one, todo):
            mark[n] = d
            if len(todo) < 12:
                print("  %s  %+5.0f mm on land beyond 60 degrees" % (n, m), flush=True)
    json.dump(mark, open(MARK, "w"), indent=0, sort_keys=True)
    soft = json.load(open(RS.MARK)) if os.path.exists(RS.MARK) else {}      # softened before this: rain_soften leaves them be
    soft.update({CF.key_name(a) + "_r.webp": mark[CF.key_name(a)] for a in ages if CF.key_name(a) in mark})
    json.dump(soft, open(RS.MARK, "w"), indent=0, sort_keys=True)


if __name__ == "__main__":
    main()
