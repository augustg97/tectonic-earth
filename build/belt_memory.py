#!/usr/bin/env python3
"""WHAT THE CRUST REMEMBERS (3.43). README 5.39.

    python belt_memory.py [--part k/n] [ages ...]     # web/fields/*_b.webp

A range keeps its stripes long after its height is gone: the Appalachians were
squeezed 300 million years ago and still run in parallel ridges. `_t` knows only
the squeeze of its own keyframe. So each cell of an age is carried back on its
plate (platerot.json, platetrack.json) through every older keyframe, and what
happened to it there is written down, in 512 x 256 texels of RGBA:

  R    how strong the old folding still is, 0..1: the shortening of `_t` times
       exp(-Myr since / 420), the strongest episodes counting most
  G,B  its axis along the folds as a double angle, turned with the plate since,
       in the same code as `_t`
  A    how far it is flat-lying layered rock that wears into plateaus with steps,
       0..1: country that lay long under a shallow sea in the last 600 million years
       (110 Myr is full), in patches of a few hundred km. The patches are a noise on
       the crust; its seed was picked so that today's Colorado Plateau, Karoo
       and Siberian plateau have it, and the Zagros and the plains not.

Reads only what is shipped (docs/fields or web/fields). About 1 s an age.
"""
import json, os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter
HERE = os.path.dirname(os.path.abspath(__file__)); WEB = os.path.join(HERE, "..", "web"); W, H = 512, 256
FLD = os.path.join(WEB, "fields") if os.path.exists(os.path.join(WEB, "fields", "phan_0000_t.webp")) else os.path.join(HERE, "..", "docs", "fields")
J = lambda f: json.load(open(os.path.join(WEB, f)))
ROT = {int(k): np.array(v) for k, v in J("platerot.json")["rot"].items()}; OLD = {int(k): np.array(v) for k, v in J("platetrack.json")["older"].items()}
nm = lambda a: "fut_%04d" % -a if a < 0 else "phan_%04d" % a if a <= 540 else "pre_%04d" % a
lon = ((np.arange(W) + .5) / W * 2 * np.pi - np.pi)[None]; la = (np.pi / 2 - (np.arange(H) + .5) / H * np.pi)[:, None]; one = np.ones((H, W))
P0 = np.stack([np.cos(la) * np.cos(lon), np.cos(la) * np.sin(lon), np.sin(la) * one], -1)
E0 = np.stack([-np.sin(lon) * one, np.cos(lon) * one, 0 * one], -1); N0 = np.stack([-np.sin(la) * np.cos(lon), -np.sin(la) * np.sin(lon), np.cos(la) * one], -1)

def mats(a):                                    # crust at age a -> where it is today
    q = ROT[a]; ax = q[:, :3] / np.maximum(np.linalg.norm(q[:, :3], axis=1, keepdims=True), 1e-9); w = q[:, 3][:, None, None]; x, y, z = ax.T; o = 0 * x
    K = np.stack([o, -z, y, z, o, -x, -y, x, o], 1).reshape(-1, 3, 3); return np.eye(3) + np.sin(w) * K + (1 - np.cos(w)) * (K @ K)

_c = {}
def frame(a):
    if a not in _c:
        f = lambda k, e="webp": Image.open(os.path.join(FLD, nm(a) + "_" + k + "." + e))
        s = np.asarray(f("p").convert("RGB").resize((W, H), 0))[..., 0].clip(0, 47)
        e = np.asarray(f("e", "avif").convert("L").resize((W, H), Image.BOX), "f4") / 127.5 - 1
        t = np.asarray(f("t").convert("RGBA").resize((W, H)), "f4")
        ang = .5 * np.arctan2(t[..., 2] / 127.5 - 1, t[..., 1] / 127.5 - 1); con = np.hypot(t[..., 1] / 127.5 - 1, t[..., 2] / 127.5 - 1).clip(0, 1)
        zz = np.sign(e) * e * e * 8000; hi = ((gaussian_filter(np.maximum(zz, 0), 2, mode=('nearest', 'wrap')) - 150) / 850).clip(0, 1) * (zz > -200)     # folds count where they stood as a range
        _c[a] = s, zz, t[..., 0] / 255 * con * hi, (np.cos(ang)[..., None] * E0 + np.sin(ang)[..., None] * N0).astype("f4"), mats(a)
    return _c[a]

def h3(i, j, k, o):
    h = (i * 374761393 + j * 668265263 + k * 1274126177 + o * 2654435761) & 0xffffffff; h = ((h ^ (h >> 13)) * 1103515245) & 0xffffffff; return ((h ^ (h >> 16)) & 0xffffff) / 16777216.
def vn(p, o):                                   # value noise on the crust itself
    i = np.floor(p).astype("i8"); f = p - i; f = f * f * (3 - 2 * f); s = 0
    for q in range(8):
        d = np.array([q & 1, q >> 1 & 1, q >> 2]); s = s + h3(*(i[..., k] + d[k] for k in range(3)), o) * np.prod(np.where(d, f, 1 - f), -1)
    return s
SEED = 3761
def patch(m, o=None):
    o = SEED if o is None else o; x = (vn(m * 9 + 40, o) * .7 + vn(m * 22 + 40, o + 7777) * .3 - .47) / .12; x = x.clip(0, 1); return x * x * (3 - 2 * x)

def bake(a, out):
    s, z, _, _, A = frame(a); t = s.copy(); m = np.einsum("hwij,hwj->hwi", A[s], P0); inv = np.swapaxes(A[s], -1, -2)
    c2 = np.zeros((H, W)); s2 = c2.copy(); wt = c2.copy(); top = c2.copy(); sea = c2.copy(); b = a
    while b < min(1000, a + 900):
        t = np.where(t >= 0, OLD[b][t.clip(0)], -1); b += 5
        dt = b - a
        if b % 10 if dt < 100 else b % 20: continue
        sb, zb, sh, ax, B = frame(b); Bt = B[t.clip(0)]; q = np.einsum("hwji,hwj->hwi", Bt, m)
        y = ((.5 - np.arcsin(q[..., 2].clip(-1, 1)) / np.pi) * H).astype(int).clip(0, H - 1); x = ((np.arctan2(q[..., 1], q[..., 0]) / (2 * np.pi) + .5) * W).astype(int) % W
        same = (t >= 0) & (sb[y, x] == t)
        if dt <= 600: sea += np.where(same & (zb[y, x] < 0) & (zb[y, x] > -900), 10 if dt < 100 else 20, 0)
        f = np.where(same, sh[y, x], 0) * np.exp(-dt / 420.); w = f ** 3; top = np.maximum(top, f)
        v = np.einsum("hwij,hwj->hwi", inv, np.einsum("hwij,hwj->hwi", Bt, ax[y, x])); e, n = (v * E0).sum(-1), (v * N0).sum(-1); r = np.maximum(e * e + n * n, 1e-9)
        c2 += w * (e * e - n * n) / r; s2 += w * 2 * e * n / r; wt += w
    G = lambda x, k: gaussian_filter(x, k, mode=("nearest", "wrap"))
    c2, s2, wt = G(c2, 1.3), G(s2, 1.3), G(wt, 1.3) + 1e-7; c2, s2 = c2 / wt, s2 / wt; con = np.hypot(c2, s2); land = z > -50
    # Where the axis swings round within a few hundred km (episodes of different ages side by side, Nevada) folds
    # drawn along it close into rings like a fingerprint: such ground remembers less.
    q = np.hypot(c2, s2) + 1e-3; t2 = G(top, 2) + 1e-3; top = top * ((np.hypot(G(c2 / q * top, 2), G(s2 / q * top, 2)) / t2 - .52) / .22).clip(0, 1)
    im = np.stack([G(top, .8), c2 * .5 + .5, s2 * .5 + .5, G((sea / 110).clip(0, 1), 1.0) * patch(m)], -1); im[..., 0] *= con.clip(0, 1) ** .5
    keep = G(land.astype("f4"), 2.5) > .02; im[~keep] = [0, .5, .5, 0]
    im = np.round(im.clip(0, 1) * [255, 255, 255, 255]).astype("u1"); im[..., :3] = (im[..., :3] // 8) * 8 + 4; im[..., 3] = 24 + (im[..., 3] // 8) * 7     # alpha never 0: see the README, 7
    p = os.path.join(out, nm(a) + "_b.webp"); Image.fromarray(im, "RGBA").save(p, "WEBP", lossless=True, method=4, exact=True); return p

def main():
    v = sys.argv[1:]; k, n = 0, 1
    if "--part" in v: i = v.index("--part"); k, n = map(int, v[i + 1].split("/")); del v[i:i + 2]
    out = os.environ.get("OUT", os.path.join(WEB, "fields")); os.makedirs(out, exist_ok=True); ages = [int(x) for x in v] or sorted(ROT)[k::n]
    for a in ages: p = bake(a, out); print(a, os.path.getsize(p) // 1024, "kB", flush=True)

if __name__ == "__main__": main()
