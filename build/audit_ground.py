"""Is any of the ground a placeholder? (3.27, README §5.22)

The share of the globe that is shelf or land with less than 2.2 m of detail
finer than ~150 km, at the 171 keyframes ground.py draws. The source had up to
6% at 440 Ma. A rebuild of an _e without ground.py after it brings that back.

    python3 audit_ground.py        # ~40 s
"""
from concurrent.futures import ProcessPoolExecutor

import numpy as np

import ground as G

LIMIT = 0.4        # percent of the globe


def one(age):
    z = G._down(G.S._read(G._path(age)))
    a = np.cos(np.radians(90 - (np.arange(G.GH) + .5) / G.GH * 180))[:, None]
    return age, float((a * ((G.fine(z) < 2.2) & (z > -300))).sum() / (a.sum() * G.GW) * 100)


if __name__ == "__main__":
    with ProcessPoolExecutor(4) as ex:
        R = list(ex.map(one, G.AGES, chunksize=8))
    bad = [r for r in R if r[1] > LIMIT]
    for a, s in bad:
        print("  %4d Ma: %.2f%% of the globe is featureless shelf or plain" % (a, s))
    print("largest %.2f%% at %d Ma" % max((s, a) for a, s in R))
    print("%d keyframes with placeholder ground" % len(bad))
