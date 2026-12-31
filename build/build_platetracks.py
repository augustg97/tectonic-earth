#!/usr/bin/env python3
"""Which plate of one keyframe is which plate of the next (3.33).

web/platerot.json holds, for every keyframe, the rotation that takes the crust
in each of 48 slots to where it is today, and the _p fields say which slot a
point is in. The slots are dealt out afresh at every keyframe, so slot 7 at
100 Ma need not be slot 7 at 105. When the timeline moves, the globe carries
the close detail it has along with the plates (web/app.js, the carried ground),
and for that it has to know where a slot's crust was at another age.

The crust says so itself. A point's present-day position is the same at every
age, so the crust of slot s at one keyframe, put back with slot q's rotation at
the next, lies inside q if q is the plate it is on by then. The slot holding
most of it wins. Plates split and join, so the answer is given both ways.

Writes web/platetrack.json: {"older": {"age": [48 slots]}, "younger": {...}}:
for each keyframe, where its slots' crust is at the next older and the next
younger one (-1: an empty slot).
"""
import json, os, sys
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")


def rot(q, p):
    a = np.asarray(q[:3], float); a = a / max(np.linalg.norm(a), 1e-9)
    c, s = np.cos(q[3]), np.sin(q[3])
    return p * c + np.cross(a, p) * s + np.outer(p @ a, a) * (1 - c)


def main():
    man = {m["age"]: m for m in json.load(open(os.path.join(WEB, "fields", "manifest.json")))}
    R = json.load(open(os.path.join(WEB, "platerot.json")))["rot"]
    ages = sorted((int(a) for a in R), key=float)
    n = 12000                                       # an even scatter of points over the sphere
    k = np.arange(n) + 0.5
    z = 1 - 2 * k / n
    lo = np.pi * (1 + 5 ** 0.5) * k
    P = np.stack([np.sqrt(1 - z * z) * np.cos(lo), np.sqrt(1 - z * z) * np.sin(lo), z], 1)

    def raster(age):
        f = man[age]["e"].replace("_e.avif", "_p.webp")
        return np.asarray(Image.open(os.path.join(WEB, "fields", f)).convert("RGB"))[..., 0]

    def at(a, p):
        h, w = a.shape
        la = np.degrees(np.arcsin(np.clip(p[:, 2], -1, 1))); lon = np.degrees(np.arctan2(p[:, 1], p[:, 0]))
        return a[np.clip(((90 - la) / 180 * h).astype(int), 0, h - 1), ((lon + 180) / 360 * w).astype(int) % w]

    A = {a: raster(a) for a in ages}
    S = {a: at(A[a], P) for a in ages}

    def step(a, b):
        out, held = [-1] * 48, 0
        for s in np.unique(S[a]):
            m = rot(R[str(a)][s], P[S[a] == s])
            best = (-1, -1.0)
            for q in np.unique(S[b]):
                r = R[str(b)][q]
                v = int((at(A[b], rot(list(r[:3]) + [-r[3]], m)) == q).sum())
                # the same rotation twice (today every plate's is none): the slot itself, then the first
                if v > best[1]: best = (int(q), v)
            out[s] = best[0]; held += best[1]
        return out, held / n

    out, kept = {"older": {}, "younger": {}}, []
    for i, a in enumerate(ages):
        for key, j in (("older", i + 1), ("younger", i - 1)):
            if 0 <= j < len(ages):
                t, h = step(a, ages[j]); out[key][str(a)] = t; kept.append((round(h, 3), a, key))
    json.dump(out, open(os.path.join(WEB, "platetrack.json"), "w"), separators=(",", ":"))
    k = np.array([x for x, _, _ in kept])
    print("%d keyframes; crust still on the plate named: median %.1f %%, least %s" % (len(ages), 100 * np.median(k), sorted(kept)[:6]))


if __name__ == "__main__":
    sys.exit(main())
