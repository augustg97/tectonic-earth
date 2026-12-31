"""The ice of every age in one picture, web/icefront.webp (3.39, README 5.34): 16 by 16
cells of 256 x 128, one a keyframe in the timeline's order, each the age's own `_i` map
shrunk, land and sea in one as the globe shows them. The moving globe and the ambient
page read from it when each place freezes or thaws between two ages. Run it after
ice_field.py.

    python build_icefront.py
"""
import json, os, sys
import numpy as np
from PIL import Image
HERE = os.path.dirname(os.path.abspath(__file__)); WEB = os.path.join(HERE, "..", "web")
sys.path.insert(0, HERE)
import crust_frame as CF
W, H = 256, 128


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def elevation(e):
    a = np.asarray(Image.open(os.path.join(WEB, "fields", e)).convert("RGB").resize((1024, 512), Image.BOX), np.float32)[..., 0] / 255 * 2 - 1
    return np.sign(a) * a * a * 8000.0


def main():
    tl = json.load(open(os.path.join(WEB, "timeline.json")))
    out = np.zeros((16 * H, 16 * W), np.uint8)
    for n, r in enumerate(tl):
        a = np.asarray(Image.open(os.path.join(WEB, "fields", CF.key_name(int(r["age"])) + "_i.webp")).convert("RGB"), np.float32)[..., 1]
        a = (a - 128) / 10
        F, S, z = a[:512], a[512:], elevation(r["e"])
        sh = ss(-1000, -120, z)
        m = np.where(z >= 0, F, S * (1 - sh) + np.maximum(F, S - 3) * sh)
        # a cell keeps one column of its far side at each edge, so the date line is no seam
        q = np.asarray(Image.fromarray(np.clip(m * 10 + 128, 0, 255).astype(np.uint8)).resize((W - 2, H), Image.BOX))
        out[(n // 16) * H:(n // 16 + 1) * H, (n % 16) * W:(n % 16 + 1) * W] = np.concatenate([q[:, -1:], q, q[:, :1]], 1)
    # how far to bend each interval's clock, so that the ice comes or goes over an even share of the globe a second
    f = (out.astype(np.float32) - 128) / 10
    cell = lambda n: f[(n // 16) * H:(n // 16 + 1) * H, (n % 16) * W + 1:(n % 16 + 1) * W - 1]
    ar = np.cos(np.radians(90 - (np.arange(H) + .5) / H * 180))[:, None] * np.ones((1, W - 2))
    bend = {}
    for n in range(len(tl) - 1):
        a, b = cell(n), cell(n + 1)
        d = ((a > 0) != (b > 0)) & (np.maximum(a, b) > .1)
        share = ar[d].sum() / ar.sum()
        if share < .01:
            continue
        g = lambda x, y: np.where(x < 0, x * (1 - .55 * ss(0, 2, y)), x)
        A, B = np.abs(g(a, b))[d], np.abs(g(b, a))[d]
        t = A / np.maximum(A + B, 1e-3)
        o = np.argsort(t); c = np.cumsum(ar[d][o]); c /= c[-1]
        q = np.interp(np.arange(1, 16) / 16, .02 + .96 * c, t[o])
        k = float(ss(.01, .05, share))
        bend[n] = [round(float(x), 3) for x in (1 - k) * np.arange(1, 16) / 16 + k * q]
    json.dump(bend, open(os.path.join(WEB, "icefront.json"), "w"), separators=(",", ":"))
    print(len(bend), "intervals bent", os.path.getsize(os.path.join(WEB, "icefront.json")))
    p = os.path.join(WEB, "icefront.webp")
    Image.fromarray(out).save(p, "WEBP", quality=84, method=6)
    print(len(tl), "ages", os.path.getsize(p))


if __name__ == "__main__":
    main()
