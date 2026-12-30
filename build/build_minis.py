#!/usr/bin/env python3
"""The world sheets a quarter as wide (3.33): web/sheets/*_s.avif -> web/sheets1024/*_s.webp.

The globe draws from these while the slider outruns the full sheets (web/app.js,
THE TIMELINE IN MOTION). They are cut from the shipped sheets, so run this after
every bake; a file older than its sheet is made again. WebP, because it decodes
in a few milliseconds and the slider needs one a frame.

  python3 build/build_minis.py [sheets dir] [out dir]
"""
import json, os, sys
from multiprocessing import Pool
from PIL import Image
try: import pillow_avif  # noqa: F401  (older Pillow)
except ImportError: pass

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "web", "sheets")
OUT = sys.argv[2] if len(sys.argv) > 2 else os.path.join(HERE, "..", "web", "sheets1024")


def one(n):
    s, d = os.path.join(SRC, n), os.path.join(OUT, n.replace(".avif", ".webp"))
    if os.path.exists(d) and os.path.getmtime(d) >= os.path.getmtime(s): return 0
    im = Image.open(s).convert("RGBA")
    # each channel alone: a resize of RGBA would weight the colour by the land flag in alpha
    Image.merge("RGBA", [c.resize((1024, 512), Image.LANCZOS if i < 3 else Image.BOX) for i, c in enumerate(im.split())]).save(
        d, "WEBP", quality=74, method=5, alpha_quality=70, exact=True)
    return 1


def main():
    os.makedirs(OUT, exist_ok=True)
    names = sorted(f for f in os.listdir(SRC) if f.endswith("_s.avif"))
    with Pool(int(os.environ.get("J", "4"))) as p: made = sum(p.imap_unordered(one, names))
    age = lambda n: int(n.split("_")[1]) * (-1 if n.startswith("fut_") else 1)
    json.dump({"w": 1024, "h": 512, "files": {str(age(n)): n.replace(".avif", ".webp") for n in sorted(names, key=age)}},
              open(os.path.join(OUT, "manifest.json"), "w"), separators=(",", ":"))
    kb = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT)) / 1024
    print("sheets1024: %d of %d made, %.0f KB in all" % (made, len(names), kb))


if __name__ == "__main__":
    main()
