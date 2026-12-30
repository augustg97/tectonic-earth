"""Ground that goes on changing after today (3.29).

    python future_ground.py [--ages -100,-50] [--part k/n] [--show DIR] [--check | --join]

The future engine moves the continents and raises new ranges, and carries
everything else along untouched: at +100 Myr the Sahara, the Congo and Siberia
had today's relief to the pixel, closed hollows the size of Britain stood full of
water in the wet Amazon, and the open ocean was either today's bathymetry or a
bare gradient with the 8-bit steps showing as rings.

  COASTS AND LOWLANDS are read through a displacement that grows with time
  (ground.py's, fixed to the crust), so a coast wanders tens of km in 50 Myr
  and the bays of +100 are not today's. No land or sea is added on average.
  THE MANTLE lifts and lowers whole regions by up to some 300 m over tens of
  millions of years (Africa's basins and swells are that); each swell comes and
  goes while the plate carries it. Never below a low plain, never on a coast.
  HOLLOWS in wet country fill with the sediment that fills every one of them in
  a few Myr, down to a shallow lake here and there. Dry basins keep theirs.
  THE DEEP SEA gets old_floor.py's swells, hotspot trails and volcanoes where
  the source has nothing; ridges and today's surveyed floor stay.

These are INVENTED within what the process allows: nothing predicts them. New
ranges, their fold fields and everything above ~900 m are left alone.
Runs last on the future's _e, after rebuild_future.py; then rederive_fields.py.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

import crust_frame as CF
import ground as G
import inland_seas as S
import map_seams as MS
import old_floor as O

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HERE, "future_ground.json")
AGES = list(range(-250, 0, 5))


def _rain(age, h, w):
    r = Image.open(os.path.join(S.WEB, "fields", CF.key_name(age) + "_r.webp")).convert("RGB").getchannel(0)
    return np.asarray(r.resize((w, h), Image.BILINEAR), np.float32) / 255


def apply(Z, age):
    import bake_lakes as BL
    t = -age
    H, W = Z.shape
    z = G._down(Z)
    km = 180.0 / G.GH * 111.2
    s = float(G._smooth(t / 110.0)) ** .8
    reach = G._g((z > -1200).astype(np.float32), 160 / km) > .02
    C = G.Crust(age, reach)
    zs = G._g(z, 1.5)
    low = 1 - .85 * G._smooth((zs - 350) / 650)
    shore = G._smooth(G._g((z > -1200).astype(np.float32), 150 / km) * 2.2 - .1)
    d = C.push(G.COAST) * (.85 * s * low * shore)
    d = d + C.push(((1500, 95, 811), (700, 50, 821))) * (s * low * G._smooth(G._g((z > 0).astype(np.float32), 200 / km) * 2.4 - 1.2))     # far inland the ground can go further
    row = np.flatnonzero(G._up((np.abs(d).sum(0) > 1e-6).astype(np.float32), H, W).ravel() > 0)
    P = O._unit(H, W)[row].T.astype(np.float32)
    for c in range(3):
        P[c] += G._up(d[c], H, W).ravel()[row]
    Zw = Z.copy().ravel()
    Zw[row] = G._look(Z, P)
    Z = Zw.reshape(H, W)
    # ---- the mantle's swells, each with its own birthday
    z = G._down(Z)
    swell = 0
    for i, (k, a) in enumerate(((1700, 150), (1700, 150), (800, 85), (800, 85), (300, 34))):
        ph = t / (62.0 if k > 1000 else 44.0) + i * 1.9
        swell = swell + a * C.noise(k, 831 + 10 * i) * np.sin(ph) * (1 if i % 2 else np.sign(np.cos(i)))
    inland = G._smooth(G._g((z > 0).astype(np.float32), 230 / km) * 2.3 - 1.15)
    swell = swell * float(G._smooth(t / 60.0)) * inland * (1 - .7 * G._smooth((G._g(z, 2) - 700) / 800))
    old = 1 - .30 * s * (1 - G._smooth((G._g(z, 6) - 700) / 600)) * inland                     # today's hills wear down
    b = G._g(np.maximum(z, 0), 9)
    new = np.where(z > 0, b + (z - b) * old + swell, z)
    new = np.where(z > 0, np.maximum(new, np.minimum(z, 25 + .22 * z)), z)
    # ---- hollows
    land = z > 0
    a = np.where(land, new, -50.0).astype(np.float32)
    f = BL.fill_depressions(a)
    pit = f - a
    wet = G._smooth((_rain(age, G.GH, G.GW) - .07) / .07)
    from scipy.ndimage import label
    L, n = label(pit > 5)
    size = np.bincount(L.ravel(), (km * km * np.maximum(np.cos(np.radians(90 - (np.arange(G.GH) + .5) / G.GH * 180)), .02))[:, None].repeat(G.GW, 1).ravel(), minlength=n + 1)
    keep = np.where((L > 0) & (size[L] < 45000) & (C.noise(520, 881) > .7), 45.0, 4.0)          # a deep lake here and there
    left = np.where(pit > 0, keep * np.tanh(pit / keep), 0)
    # a hollow the size of a country is filled wherever it is: the lake would end in a ruled line where the rain does
    a = np.where(land, a + (pit - left) * np.maximum(np.maximum(wet, .35 * s), .93 * (size[L] > 60000) * (L > 0)), z)
    Z = Z + G._up((a - z).astype(np.float32), H, W)
    Z = np.where((Zw.reshape(H, W) > 0) & (Z <= 0), 2.0, Z).astype(np.float32)
    # ---- the deep sea
    top, isl = O.apply(Z, age)
    q = np.clip(Z, -7000, 0)
    q = q - G._g(q, 7)
    rough = np.sqrt(G._g(q * q, 14))
    m = float(G._smooth((t - 5) / 70)) * (1 - .8 * G._smooth((rough - 55) / 160))
    return Z + (top - Z) * m, isl


def bake(age, show=None):
    p = G._path(age)
    was = S._digest(p)
    Z = S._read(p)
    out, isl = apply(Z, age)
    out = MS.ease(out)
    print("%+5d Myr  land %.2f%% -> %.2f%%" % (-age, 100 * (Z >= 0).mean(), 100 * (out >= 0).mean()), flush=True)
    if show:
        os.makedirs(show, exist_ok=True)
        np.save(os.path.join(show, "fg_%d.npy" % age), out[::2, ::2])
        return
    e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
    Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)
    open(os.path.join(HERE, ".future_ground_%s" % CF.key_name(age)), "w").write(S._digest(p) + " " + was)


def main():
    odd = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--ages", "--part", "--show", "--join", "--check")]
    if odd:
        sys.exit("unknown %s; write --ages A,B with a space" % odd[0])    # read as no --ages, it would do every one
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    left = [f for f in os.listdir(HERE) if f.startswith(".future_ground_")]
    moved = {}
    for f in left:
        now, was = open(os.path.join(HERE, f)).read().split()
        mark[f[15:]] = now
        moved[f[15:]] = (was, now)
    if "--join" in sys.argv:
        json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
        MS.hand_on(moved, STATE)
        [os.remove(os.path.join(HERE, f)) for f in left]
        return 0
    ages = [int(a) for a in arg("--ages", ",".join(map(str, AGES))).split(",")]
    k, n = [int(x) for x in arg("--part", "0/1").split("/")]
    show = arg("--show", None)
    todo = [a for a in ages if show or mark.get(CF.key_name(a)) != S._digest(G._path(a))]
    if "--check" in sys.argv:
        print("%d of %d keyframes to do" % (len(todo), len(ages)))
        return 1 if todo else 0
    for a in todo[k::n]:
        bake(a, show)


if __name__ == "__main__":
    sys.exit(main())
