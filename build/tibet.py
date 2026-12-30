"""Tibet between the collision and today: a plateau, 15-40 Ma (3.28).

    python3 tibet.py [--check]        edits the shipped _e, once each

The source draws a table at 7300-8000 m from the first keyframe after the
collision (40 Ma) to 20 Ma, where the encoding clips, with a cliff round it.
Nothing on Earth stands that high over a thousand kilometres: it wore a white
ring of snow in the middle of a desert at 35 Ma. Published heights for the
Lhasa and Qiangtang terranes are 4 to 5 km, with ranges on them, from the
Eocene on; the plateau reached near its present width later.

Heights above a knee are drawn in towards that, and the flat top gets ranges
and basins some hundreds of metres high, fixed to the crust (ground.Crust), so
they are the same ones at every keyframe. The cliff becomes a wandering
mountain front: 80 km down towards India, some 400 km towards Asia. THE HEIGHT IS PUBLISHED, THE RANGES ON TOP
ARE GENERATED.

Then rederive_fields.py --ages 15,20,25,30,35,40, ice_field.py --only the same.
"""
import json
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import ground as G
import inland_seas as S

STATE = os.path.join(S.WEB, "tibet.json")
BOX = (60, 112, 8, 48)                    # lon, lat
# age: knee, share of the height above it that stays (the table ends near 4600-5000 m)
AGES = {15: (4600, .20), 20: (3200, .36), 25: (3000, .35), 30: (3000, .32), 35: (2800, .31), 40: (2600, .30)}


def apply(Z, age):
    if age not in AGES:
        return Z
    knee, k = AGES[age]
    H, W = Z.shape
    z = G._down(Z)
    lon = (np.arange(G.GW) + .5) / G.GW * 360 - 180
    lat = 90 - (np.arange(G.GH) + .5) / G.GH * 180
    LO, LA = np.meshgrid(lon, lat)
    e = np.minimum(np.minimum(LO - BOX[0], BOX[1] - LO), np.minimum(LA - BOX[2], BOX[3] - LA))
    box = G._smooth(e / 4)
    km = 180.0 / G.GH * 111.2
    from scipy.ndimage import binary_dilation, distance_transform_edt as edt, label
    seed = (z > knee + 1500) & (box > 0)
    lab, n = label(seed, np.ones((3, 3)))
    if not n:
        return Z
    seed = lab == np.argmax(np.bincount(lab[seed]))          # the plateau, not the Tian Shan
    reach = G._g((box > 0).astype(np.float32), 3) > .5
    C = G.Crust(age, reach)
    ridge = 1 - np.abs(C.noise(170, 923, 2))                 # ranges, about unit height
    broad, fine = C.noise(420, 911), C.noise(60, 937, 2)
    # the ground it stands on, carried in under it from outside
    wide = binary_dilation(seed, iterations=4)
    _, (iy, ix) = edt(wide, return_indices=True)
    floor = np.where(wide, G._g(z[iy, ix], 6), z)
    d, (jy, jx) = edt(~seed, return_indices=True)
    north = G._smooth((jy - np.arange(G.GH)[:, None]) * km / 200 + .4)
    # km from the front, inside positive; the front wanders
    sd = (edt(seed) - d) * km + 65 * C.noise(330, 951) + 28 * C.noise(130, 953)
    run = 80 + 340 * G._g(north.astype(np.float32), 8)       # it comes down 80 km to India, 420 km to Asia
    p_ = np.clip((sd + run) / (run + 70), 0, 1)
    p_ = p_ * p_ * (3 - 2 * p_)
    top = np.median(np.where(z > knee, knee + (z - knee) * k, z)[seed]) - 150
    up = top + 260 * broad + 520 * (ridge - .35) + 190 * fine
    foot = 4 * p_ * (1 - p_) * (420 * (ridge - .3) + 260 * fine)
    dry = np.where(wide, 1, G._smooth((z - 20) / 200))
    new = floor + ((up - floor) * p_ + foot) * dry
    new = np.where(z > 60, np.maximum(new, 40), new)
    d = (new - z) * box
    # over the old table's cliff the new ground replaces the file's own cells
    m = G._up(np.clip(G._g(binary_dilation(wide, iterations=2).astype(np.float32), 1.5), 0, 1), H, W)
    return ((Z + G._up(d.astype(np.float32), H, W)) * (1 - m) + G._up(new.astype(np.float32), H, W) * m).astype(np.float32)


def main():
    from PIL import Image
    import crust_frame as CF
    mark = json.load(open(STATE)) if os.path.exists(STATE) else {}
    todo = [a for a in AGES if mark.get(CF.key_name(a)) != S._digest(G._path(a))]
    print("%d of %d keyframes to do" % (len(todo), len(AGES)))
    if "--check" in sys.argv:
        return 1 if todo else 0
    for a in todo:
        p = G._path(a)
        Z = S._read(p)
        out = apply(Z, a)
        e = (np.sign(out) * np.sqrt(np.clip(np.abs(out) / 8000.0, 0, 1)) + 1) / 2
        Image.fromarray((np.clip(e, 0, 1) * 255 + .5).astype(np.uint8)).convert("RGB").save(p, "AVIF", quality=90, speed=6)
        was = Z > 6000
        print("  %d Ma: above 5 km %.2f -> %.2f of the high ground, top %d -> %d m" % (
            a, (Z[was] > 5000).mean() if was.any() else 0, (out[was] > 5000).mean() if was.any() else 0, Z.max(), out[was].max() if was.any() else 0))
        mark[CF.key_name(a)] = S._digest(p)
        json.dump(mark, open(STATE, "w"), indent=0, sort_keys=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
