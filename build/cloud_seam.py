"""The NASA cloud picture without its straight cut at the date line (3.57).

    python3 cloud_seam.py SRC.jpg OUT.jpg

The first and the last column of the composite were taken on different days, and where one day was cloudy
and the other clear the cut ran down the sky as a ruled line. No cloud is moved: the jump in brightness is
measured along the cut and taken up by both sides, each half of it, fading out over some 3 to 9 degrees, a
distance that wanders. The last few pixels cross over into each other. (Carrying one side on as its mirror
picture was tried: it made ink blots.) Saved with the source's own tables. Run once only, on the original."""
import sys
import numpy as np
from PIL import Image

im = Image.open(sys.argv[1]); a = np.asarray(im.convert("L")).astype("f8"); H, W = a.shape; N = 200
def soft(v, s):                                               # a Gaussian down the rows
    r = int(3 * s); k = np.exp(-0.5 * (np.arange(-r, r + 1) / s) ** 2); return np.convolve(np.pad(v, r, "edge"), k / k.sum(), "valid")
R, L = a[:, :N], a[:, ::-1][:, :N]                            # from the cut outward, to the east and to the west
rng = np.random.default_rng(357)
way = lambda: 58 + 26 * np.clip(sum(s * np.interp(np.linspace(0, n, H), np.arange(n + 1), rng.uniform(-1, 1, n + 1)) for n, s in ((17, 1), (47, 0.7), (120, 0.4))) / 1.2, -1, 1)
x = np.arange(N)[None, :]; R2, L2 = R.copy(), L.copy()
for s, far in ((26, 1.0), (7, 0.42), (2.2, 0.16)):            # the broad jump over a long way, what is left of it over shorter ones
    jump = soft(L2[:, :max(3, int(s))].mean(1) - R2[:, :max(3, int(s))].mean(1), s)[:, None]
    for side, sign in ((R2, 0.5), (L2, -0.5)):
        t = np.clip(1 - x / (way()[:, None] * 2 * far), 0, 1); t = t * t * (3 - 2 * t)
        mean = np.maximum(soft(side[:, :max(3, int(s))].mean(1), s)[:, None], 6)
        side += sign * jump * t * np.clip(0.35 + 0.65 * side / mean, 0, 2.2)     # a cloud takes more of it than the gap beside it
w = 0.5 * np.clip(1 - x / 5, 0, 1); R3, L3 = R2 * (1 - w) + L2 * w, L2 * (1 - w) + R2 * w
b = a.copy(); b[:, :N] = R3; b[:, -N:] = L3[:, ::-1]
out = Image.fromarray(np.uint8(np.clip(np.rint(b), 0, 255))).convert(im.mode)
out.save(sys.argv[2], "JPEG", qtables=im.quantization, optimize=True, progressive=True)
c = np.asarray(Image.open(sys.argv[2]).convert("L")).astype("f8"); rest = np.abs(c - a)[:, N + 8:-N - 8]
step = lambda p: np.abs(np.array([soft(p[:, 0:6].mean(1) - p[:, -6:].mean(1), 16)])).max()
print("largest jump at the cut %.0f, now %.0f of 255; the rest changed by %.3f on average, most %d" % (step(a), step(c), rest.mean(), rest.max()))
