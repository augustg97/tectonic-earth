#!/usr/bin/env python3
"""Fit the drift between keyframes to the ground it carries (3.40).

`_v` says how far each plate turns from one keyframe to the next, and the maps
say where its coasts and ranges stand at both. The two come from different
places and do not always agree: from 95 to 90 Ma the Andean coast of the maps
lies 200 km from where South America's rotation would leave it. While time runs
the picture of one age is carried toward the other along `_v`, so there every
such coast was drawn twice, faded from one place to the other, and jumped back
at the next keyframe.

For each pair this carries the younger map to the older along the drift, finds
the smooth motion that still lies between the two (TV-L1 optical flow on land,
shelf and height), and adds it to `_v` near land. It corrects what is drawn, not
the plates: rotations, slots and labels stay as they were, and at a keyframe
nothing changes at all.

Writes the files in place, once: build/drift_fit.json holds the hash of each
file it has written, and one already fitted is left alone.

    python3 drift_fit.py                 # all that are due
    python3 drift_fit.py 80 85 90 --dry  # only measure
    python3 drift_fit.py --part 0/4      # one of four shares of the work
"""
import hashlib, json, os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, map_coordinates
from skimage.registration import optical_flow_tvl1

HERE = os.path.dirname(os.path.abspath(__file__))
F = os.path.join(HERE, "..", "web", "fields")            # build_site.py copies them to docs/, emptying that folder first: writing there while it runs loses files
DONE = os.path.join(HERE, "drift_fit.json")
PARTS = os.path.join(HERE, "cache", "drift_fit")           # one small file per age, so that four shares can run at once; gathered at the start of the next run
W, H, V = 1024, 512, 12.0
LON, LAT = np.meshgrid((np.arange(W) + .5) / W * 360 - 180, 90 - (np.arange(H) + .5) / H * 180)
lo, la = np.radians(LON), np.radians(LAT)
P = np.stack([np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)], -1)
E = np.stack([-np.sin(lo), np.cos(lo), 0 * lo], -1)
N = np.stack([-np.sin(la) * np.cos(lo), -np.sin(la) * np.sin(lo), np.cos(la)], -1)


def height(m):
    a = np.asarray(Image.open(os.path.join(F, m["e"])).convert("L"), np.float32) / 255 * 2 - 1
    h = np.sign(a) * a * a * 8000
    return h


def down(a): return a.reshape(H, a.shape[0] // H, W, a.shape[1] // W).mean((1, 3))


def pad(a, n=64):                       # round the back of the globe
    return np.concatenate([a[:, -n:], a, a[:, :n]], 1)


def at(a, p):
    r = (90 - np.degrees(np.arcsin(np.clip(p[..., 2], -1, 1)))) / 180 * H - .5
    c = ((np.degrees(np.arctan2(p[..., 1], p[..., 0])) + 180) / 360 * W - .5) % W
    b = np.concatenate([a, a[:, :1]], 1)
    if a.ndim == 2: return map_coordinates(b, [r, c], order=1, mode="nearest")
    return np.stack([map_coordinates(b[..., k], [r, c], order=1, mode="nearest") for k in range(a.shape[-1])], -1)


def unit(p): return p / np.linalg.norm(p, axis=-1, keepdims=True)


def sig(h):
    s = down(1 / (1 + np.exp(-np.clip(h, -4000, 4000) / 180)))
    return gaussian_filter(s + .30 * down(np.clip((h + 2600) / 2400, 0, 1)) + .45 * down(np.clip(h / 4500, 0, 1)), .8, mode=("nearest", "wrap"))


def even(D, land):                      # the shader's own evening-out (index__MVFRAG, pass 0), as a box in longitude and latitude
    w = .03 + land; s = 1.72 / (180 / H)
    c = np.maximum(np.cos(la), .12); out = np.zeros_like(D)
    f = lambda a: gaussian_filter(a, (s, s * 1.15), mode=("nearest", "wrap"))
    ww = f(w)
    for k in range(3): out[..., k] = f(D[..., k] * w) / ww
    return out - P * (out * P).sum(-1, keepdims=True)


def back(D):                            # for each point of the older map the crust of the younger one that has come there
    x = unit(P - D)
    for _ in range(6): x = unit(P - at(D, x))
    return x


def strain(D):                          # how fast neighbours part, per interval
    c = np.maximum(np.cos(la), .15)[..., None]; h = np.pi / H
    x, y = (np.roll(D, -2, 1) - np.roll(D, 2, 1)) / (4 * h * c), (np.roll(D, -2, 0) - np.roll(D, 2, 0)) / (4 * h)
    return np.sqrt((x ** 2).sum(-1) + (y ** 2).sum(-1))


def calm(R, lim=.20):
    """Where a sea floods a continent's middle the flow makes room for it by drawing
    the land out, and grain on that land was combed into streaks. Crust gives by a
    fifth at most in one interval; a correction that asks for more is evened out
    over a wider neighbourhood until it does not."""
    f = lambda R, s: np.stack([gaussian_filter(R[..., k], s, mode=("nearest", "wrap")) for k in range(3)], -1)
    for s in (3, 5, 8, 12):
        q = np.clip(2.5 * gaussian_filter(np.clip((strain(R) - lim) / lim, 0, 1), s * .6, mode=("nearest", "wrap")), 0, 1)[..., None]
        R = R * (1 - q) + f(R, s) * q
    return R


def fit(mA, mB):
    v = np.asarray(Image.open(os.path.join(F, mA["v"])).convert("RGB"), np.float32)
    dE, dN = np.radians((v[..., 0] / 127.5 - 1) * V), np.radians((v[..., 1] / 127.5 - 1) * V)
    D0 = E * dE[..., None] + N * dN[..., None]
    hA, hB = height(mA), height(mB); sA, sB = sig(hA), sig(hB); lA = down(np.clip((hA + 1800) / 1700, 0, 1)); landB = down((hB > 0).astype(np.float32))
    lndA = down((hA > 0).astype(np.float32))
    def score(D):
        a = at(lndA, back(even(D, lA))); w = np.cos(la)
        return float((np.abs(a - landB) * w).sum() / max((landB * w).sum(), 1e-6))
    D = D0.copy(); s0 = score(D); best = (s0, D0)
    for turn in range(2):
        x = back(even(D, lA)); aw = at(sA, x)
        fr, fc = optical_flow_tvl1(pad(sB), pad(aw), attachment=20, tightness=.15, num_warp=5, num_iter=10, dtype=np.float32)
        fr, fc = fr[:, 64:-64], fc[:, 64:-64]
        c = np.cos(la); n = np.radians(fr * 180 / H); e = np.radians(-fc * 360 / W) * c          # row down is south; the crust has to go the other way
        k = np.clip((80 - np.abs(LAT)) / 8, 0, 1) * np.minimum(1, np.radians(5) / np.maximum(np.hypot(e, n), 1e-9))
        e, n = [gaussian_filter(q * k, 1.6, mode=("nearest", "wrap")) for q in (e, n)]
        R = E * e[..., None] + N * n[..., None]
        near = np.clip(gaussian_filter(np.maximum(landB, at(lndA, x)), 7, mode=("nearest", "wrap")) * 3, 0, 1)[..., None]
        D = D + at(R * near, unit(P + D)); D = D - P * (D * P).sum(-1, keepdims=True)
        s = score(D)
        if s < best[0]: best = (s, D.copy())
    D = D0 + calm(best[1] - D0); D = D - P * (D * P).sum(-1, keepdims=True); best = (score(D), D)
    dE, dN = np.degrees((D * E).sum(-1)), np.degrees((D * N).sum(-1))
    out = v.copy(); out[..., 0] = np.clip(np.round((dE / V * .5 + .5) * 255), 0, 255); out[..., 1] = np.clip(np.round((dN / V * .5 + .5) * 255), 0, 255)
    r = np.degrees(np.linalg.norm(D - D0, axis=-1))
    return out.astype(np.uint8), s0, best[0], float(r[lndA > .5].mean()) if (lndA > .5).any() else 0, float(r.max())


def main():
    man = sorted(json.load(open(os.path.join(F, "manifest.json"))), key=lambda m: m["age"])
    for m in man: m["v"] = m["e"].replace("_e.avif", "_v.webp")
    done = json.load(open(DONE)) if os.path.exists(DONE) else {}
    os.makedirs(PARTS, exist_ok=True)
    for f in os.listdir(PARTS): done[f[:-5]] = json.load(open(os.path.join(PARTS, f)))
    if "--gather" in sys.argv: json.dump(done, open(DONE, "w"), indent=0, sort_keys=True); print(len(done), "fitted"); return
    want = [int(a) for a in sys.argv[1:] if a.lstrip("-").isdigit()]; dry = "--dry" in sys.argv
    part = next((sys.argv[i + 1] for i, a in enumerate(sys.argv) if a == "--part"), "0/1").split("/")
    todo = []
    for a, b in zip(man, man[1:]):
        if want and a["age"] not in want: continue
        if done.get(str(a["age"])) == hashlib.sha1(open(os.path.join(F, a["v"]), "rb").read()).hexdigest(): continue
        todo.append((a, b))
    for a, b in todo[int(part[0])::int(part[1])]:
        img, s0, s1, m, mx = fit(a, b)
        print("%5d  land drawn twice %5.1f%% -> %5.1f%%   moved %.2f deg on land, most %.1f" % (a["age"], 100 * s0, 100 * s1, m, mx), flush=True)
        if dry: continue
        t = os.path.join(F, a["v"]); Image.fromarray(img).save(t + ".tmp", "WEBP", lossless=True, method=6); os.replace(t + ".tmp", t)
        json.dump(hashlib.sha1(open(os.path.join(F, a["v"]), "rb").read()).hexdigest(), open(os.path.join(PARTS, "%d.json" % a["age"]), "w"))


if __name__ == "__main__":
    main()
