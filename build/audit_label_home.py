"""Is every name standing on its own ground? (3.24)

The older label audits ask whether a name is on the right KIND of ground and
whether it jumps. A desert in the wrong desert passes both. This one asks what
crust is under the name, by carrying the drawn position back to the present day
on the plate it stands on, and compares that with the coordinate in features.py.

  HOME    the crust under a land or basin name is not its own (further away than
          the step label_place.py is allowed to take, plus a margin)
  MEDIUM  a sea on land, or a land name in water, at more than a quarter of its
          keyframes, unless the name is listed below with the reason
  SLIDE   between two keyframes the name moves in a way its own crust does not
  DRAW    app.js moves names again as it draws them

    ../venv/bin/python audit_label_home.py [--all]
"""
import json
import math
import os
import re
import sys

import numpy as np

import crust_frame as CF
import label_place as LP

MARGIN = 3.0
SLIDE = 10.0       # degrees in 5 Myr: 220 mm a year, faster than India went
# Water this map's elevation model leaves dry; each card says so.
# None since 3.25: inland_seas.py floods the six there were.
DRY = set()
# Ground that was under water, or is drawn so: shelves, platforms, drowned blocks.
WET = {"Michigan Basin": "a marine basin for all of its life", "Oaxaquia": "a flooded shelf",
       "Antler Belt": "a submarine wedge", "Greater Adria": "a drowned carbonate platform",
       "Greater India": "vanished crust, drawn as shelf", "Lachlan Orogen": "built from ocean floor",
       "Argoland": "sinking as it rifted", "Kolyma-Omolon Terrane": "a terrane at sea",
       "Lhasa Terrane": "a terrane at sea", "Tarim Block": "a flooded platform",
       "Annamia": "a flooded platform", "West Siberian Basin": "a marine basin",
       "Sibumasu": "a terrane at sea", "Avalon Deep-Water Realm": "deep sea floor"}

# Names whose own ground the plate raster gives partly to a neighbour. They are
# judged by the best witness within 3 degrees of the name, so a name that leaves
# its island is still caught.
SPLIT = {"Madagascar": "its eastern half is drawn on the Indian plate, 90 to 80 Ma"}


def sep(a, b):
    return math.degrees(math.acos(max(-1.0, min(1.0, float(CF.unit(*a) @ CF.unit(*b))))))


def main():
    import build_webdata as B
    import features as F
    labels = json.load(open(os.path.join(CF.WEB, "labels.json")))
    loose = set(LP.GAPS) | set(LP.RIDGES) | LP.GIVEN | LP.MEANS | LP.FLOOR | set(B.PLATEAU_LABEL)
    out, n = [], 0
    for l in labels:
        tr = [t for t in l.get("tr") or [] if t[0] >= 0]
        name, water = l["n"], l["t"] in ("sea", "ocean")
        if not tr:
            continue
        n += 1
        lo, hi = min(l["a0"], l["a1"]), max(l["a0"], l["a1"])
        if tr[0][0] > max(0, lo) + 1e-6 or tr[-1][0] < min(hi, 1000) - 1e-6:
            out.append(("SHORT", name, f"track {tr[0][0]}..{tr[-1][0]} for a window {lo}..{hi}"))
        tr = [t for t in tr if lo - 1e-6 <= t[0] <= hi + 1e-6] or tr
        if name not in loose and name not in LP.ADDRESS and name not in LP.RIDES:
            reach = max(LP.SEA_REACH if water else LP.LAND_REACH.get(l["t"], LP.DEFAULT_REACH),
                        LP.REACH.get(name, 0.0), 8.0 if hi > 545 else 0.0)
            # The small terranes ride plates the shipped raster has no slot for:
            # for those the reference track (pyGPlates) is the better witness.
            ref = {t[0]: t[1:] for t in CF._reference().get("%.2f,%.2f" % (l["lon"], l["lat"]), [])}
            near = [(0, 0), (-3, 0), (3, 0), (0, -3), (0, 3)] if name in SPLIT else [(0, 0)]
            far = [(min(min(sep(CF.home(a, x + i, y + j), (l["lon"], l["lat"])) for i, j in near),
                        sep(ref[a], (x, y)) if a in ref else 999.0), a) for a, x, y in tr if a <= 540]
            bad = [q for q in far if q[0] > reach + MARGIN]
            if len(bad) > max(1, 0.1 * len(far)):
                out.append(("HOME", name, "%d of %d keyframes; worst %.0f deg at %g Ma" % ((len(bad), len(far)) + max(bad))))
        if name not in B.PLATEAU_LABEL and name not in LP.WET_OK and name not in DRY and name not in WET:
            z = [(LP.height(a, x, y), a) for a, x, y in tr]
            bad = [a for h, a in z if (h > 0 if water else h < -5)]
            if len(bad) > 0.25 * len(z):
                out.append(("MEDIUM", name, f"{len(bad)} of {len(z)} keyframes, first {bad[0]:g} Ma"))
        if name not in loose:
            whole = [t for t in l["tr"] if t[0] >= max(0, lo) - 5]      # the app reads to the next keyframe
            for p, q in zip(whole, whole[1:]):
                if q[0] > 1000:
                    continue
                M0, M1 = CF._mats(p[0]), CF._mats(q[0])
                s = CF.slot_at(p[0], p[1], p[2])
                there = CF.lonlat(M1[s].T @ (M0[s] @ CF.unit(p[1], p[2])))
                # by its own plate, or no further than a slow continent goes
                d = min(sep(there, q[1:]), sep(p[1:], q[1:]))
                if d > SLIDE:
                    out.append(("SLIDE", name, f"{d:.0f} deg against its own plate, {p[0]:g} to {q[0]:g} Ma"))
    app = open(os.path.join(CF.WEB, "app.js")).read()
    body = re.search(r"function labelPos\(l\)\{(.*?)\}", app)
    if not body or body.group(1).strip() != "return trackPos(l.tr,l.lon,l.lat);" or re.search(r"function snapLabel", app):
        out.append(("DRAW", "app.js", "labelPos() must draw the baked track and nothing else"))
    for k, name, why in sorted(out):
        print(f"  {k:7s} {name:32s} {why}")
    print(f"audit_label_home: {n} tracked names, {len(out)} findings")
    return 1 if out else 0


if __name__ == "__main__":
    sys.exit(main())
