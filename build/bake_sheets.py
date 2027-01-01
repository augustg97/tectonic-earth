"""Bake every keyframe's WORLD SHEET on this machine's GPU and ship it (WP-10, plan A3).

A sheet is one keyframe's whole shaded world -- the terrain shader rendered
once into a 4096x2048 equirect target with the ocean mask in alpha -- and the
app's lite material draws the globe and the map from two of them per frame at
a few texture reads a pixel. The app can bake its own sheets on the fly; this
script bakes all 251 once, on a real GPU, and encodes them so that playback
and the ambient build never run the terrain shader at all.

    python3 bake_sheets.py                    # all keyframes, 4096 wide, into ../web/sheets
    python3 bake_sheets.py --range 90-110     # a slice
    python3 bake_sheets.py --width 8192 --lean --quality 78   # the large set (3.51), and the 4096 and 2048 ones from the same pictures
    python3 bake_sheets.py --lean             # 4096, and the lean set (the ambient build's) into ../web/sheets2048
    python3 bake_sheets.py --quality 80       # AVIF quality (default 82)

Since 3.45 a sheet is laid from finished ground (sheetFromGround in app.js):
all 328 tiles of the first level, with their valleys, real ground and sea
floor, so that the globe looks the same before the close ground loads and
after. It needs workers and about a second a sheet on an M5 Ultra.

It drives the real app headless through _verify.html?bake= (the same driver
the screenshot harness uses), waits for every requested sheet to land in
build/verify/, then encodes each PNG to AVIF with alpha into web/sheets/ and
writes web/sheets/manifest.json ({w, h, files: {age: file}}). build_site.py
copies web/sheets/ to docs/. Chrome is found at CHROME (env) or the usual
macOS / Linux paths; the bake needs a real GPU -- software GL takes minutes
per sheet and is only for verifying the pipeline.

The large set is not committed here: its files go to the map repository
(README 5.48), only web/sheets8192/manifest.json stays.

Chrome is started afresh for every 40 ages, and again when nothing has landed
for 45 s; a picture counts once its last bytes are there (3.51).

A shader change invalidates every sheet: re-run this (about a minute of GPU
for the render, ten to twenty for the encode) and bump SHEET_V in web/app.js.
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")
VERIFY = os.path.join(HERE, "verify")
SERVE_PORT, RECV_PORT = 8899, 8901
CHROME_CANDIDATES = [
    os.environ.get("CHROME", ""),
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/usr/bin/google-chrome", "/usr/bin/chromium", "/usr/bin/chromium-browser",
    "/opt/pw-browsers/chromium",
]


def _port_up(port):
    import socket
    s = socket.socket(); s.settimeout(0.3)
    try:
        s.connect(("127.0.0.1", port)); return True
    except OSError:
        return False
    finally:
        s.close()


def _whole(p):
    """A PNG that has arrived to its last byte."""
    try:
        with open(p, "rb") as f:
            f.seek(-12, 2)
            return f.read()[4:8] == b"IEND"
    except OSError:
        return False


def _encode(job):
    from PIL import Image
    Image.MAX_IMAGE_PIXELS = None
    try:
        import pillow_avif  # noqa: F401
    except ImportError:
        pass
    src, out, lean, quality, keep = job
    im = Image.open(src).convert("RGBA")
    im.save(out, "AVIF", quality=quality, speed=6)
    for w, f in lean:
        # each channel alone: a resize of RGBA would weight the colour by the land flag in alpha
        os.makedirs(os.path.dirname(f), exist_ok=True)
        Image.merge("RGBA", [c.resize((w, w // 2), Image.BOX) for c in im.split()]).save(f, "AVIF", quality=82, speed=6)
    if not keep:
        os.remove(src)
    return os.path.getsize(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--width", type=int, default=4096)
    ap.add_argument("--range", default=None, help="i0-i1 keyframe indices (timeline order)")
    ap.add_argument("--quality", type=int, default=82)
    ap.add_argument("--out", default=None, help="output directory (default: web/sheets at 4096, web/sheets<width> otherwise)")
    ap.add_argument("--keep-png", action="store_true")
    ap.add_argument("--lean", action="store_true", help="also cut the smaller sets (4096 and 2048) from the same pictures")
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 4) // 4), help="encoders at once")
    ap.add_argument("--flat", action="store_true", help="straight from the terrain shader, as before 3.45")
    ap.add_argument("--software", action="store_true", help="allow SwiftShader (very slow)")
    a = ap.parse_args()

    manifest = json.load(open(os.path.join(WEB, "fields", "manifest.json")))
    n = len(manifest)
    i0, i1 = (0, n - 1) if not a.range else [int(x) for x in a.range.split("-")]
    chrome = next((c for c in CHROME_CANDIDATES if c and os.path.exists(c)), None)
    if not chrome:
        raise SystemExit("bake_sheets: no Chrome found; set CHROME=/path/to/chrome")

    procs = []
    try:
        if not _port_up(SERVE_PORT):
            procs.append(subprocess.Popen([sys.executable, os.path.join(HERE, "serve.py"), str(SERVE_PORT)],
                                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        if not _port_up(RECV_PORT):
            procs.append(subprocess.Popen([sys.executable, os.path.join(HERE, "verify_server.py")],
                                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
        time.sleep(1.0)
        os.makedirs(VERIFY, exist_ok=True)
        for i in range(i0, i1 + 1):
            p = os.path.join(VERIFY, "sheet_%03d.png" % i)
            if os.path.exists(p):
                os.remove(p)
        flags = ["--headless=new", "--no-first-run", "--window-size=1400,1000"]
        if sys.platform != "darwin":
            # Chromium on Linux refuses to start as root without these; Chrome on
            # a Mac neither needs nor minds them.
            flags += ["--no-sandbox", "--disable-gpu-sandbox", "--disable-dev-shm-usage"]
        if a.software:
            flags += ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"]
        # BAKE_APP=_bakeapp.html points the driver at a frozen copy of the page,
        # so a long bake does not pick up edits to app.js mid-run (a chunk that
        # loads a half-edited page bakes nothing and says so late).
        tail = ("&flat=1" if a.flat else "") + ("&app=" + os.environ["BAKE_APP"] if os.environ.get("BAKE_APP") else "")
        print("bake_sheets: %d sheets at %dx%d via %s" % (i1 - i0 + 1, a.width, a.width // 2, chrome))
        png = lambda i: os.path.join(VERIFY, "sheet_%03d.png" % i)
        quiet = 600 if a.software else 45
        for _go in range(5):
            runs = []
            for i in range(i0, i1 + 1):
                if _whole(png(i)):
                    continue
                if runs and runs[-1][1] == i - 1 and i - runs[-1][0] < 40:
                    runs[-1][1] = i
                else:
                    runs.append([i, i])
            for lo, hi in runs:
                profile = tempfile.mkdtemp(prefix="tectonic-bake-")
                url = "http://127.0.0.1:%d/_verify.html?bake=%d-%d&sheet=%d%s" % (SERVE_PORT, lo, hi, a.width, tail)
                c = subprocess.Popen([chrome] + flags + ["--user-data-dir=" + profile, url], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                n_had, since = -1, time.time()
                while True:
                    have = sum(_whole(png(i)) for i in range(lo, hi + 1))
                    if have != n_had:
                        n_had, since = have, time.time()
                        print("\r  %d / %d sheets landed" % (sum(_whole(png(i)) for i in range(i0, i1 + 1)), i1 - i0 + 1), end="", flush=True)
                    if have == hi - lo + 1 or time.time() - since > quiet:
                        break
                    time.sleep(1)
                c.terminate()
                c.wait()
                shutil.rmtree(profile, ignore_errors=True)
        print()
        missing = [i for i in range(i0, i1 + 1) if not _whole(png(i))]
        if missing:
            print("bake_sheets: %d sheet(s) never arrived: %s ..." % (len(missing), missing[:5]))
    finally:
        for p in procs:
            p.terminate()

    # Encode. AVIF with alpha: the ocean mask survives, and a shaded world is
    # photographic content, which is where AV1 earns its keep (README 7.13).
    from PIL import features
    try:
        import pillow_avif  # noqa: F401
    except ImportError:
        if not features.check("avif"):
            raise SystemExit("bake_sheets: pip install pillow-avif-plugin")
    # THE SET'S FOLDER FOLLOWS ITS WIDTH (3.20). There was one output folder,
    # so `--width 2048` wrote the lean set over the 4096 one it had just been
    # run after, and left web/sheets2048 holding the previous release's
    # sheets: a chained "4096, then 2048" bake shipped neither. 4096 goes to
    # web/sheets, any other width to web/sheets<width>, unless --out says.
    OUT = a.out or (os.path.join(WEB, "sheets") if a.width == 4096 else os.path.join(WEB, "sheets%d" % a.width))
    os.makedirs(OUT, exist_ok=True)
    mpath = os.path.join(OUT, "manifest.json")
    m = json.load(open(mpath)) if os.path.exists(mpath) else {"w": a.width, "h": a.width // 2, "files": {}}
    if m.get("w") != a.width:
        m = {"w": a.width, "h": a.width // 2, "files": {}}
    total, jobs = 0, []
    for i in range(i0, i1 + 1):
        src = os.path.join(VERIFY, "sheet_%03d.png" % i)
        if _whole(src):
            name = manifest[i]["e"].replace("_e.avif", "_s.avif").replace("_e.webp", "_s.avif")
            jobs.append((src, os.path.join(OUT, name), [(w, os.path.join(WEB, "sheets" + ("" if w == 4096 else str(w)), name)) for w in (4096, 2048) if a.lean and w < a.width], a.quality, a.keep_png))
            m["files"][str(manifest[i]["age"])] = name
    from multiprocessing import Pool
    with Pool(a.jobs) as pool:
        for k, size in enumerate(pool.imap_unordered(_encode, jobs)):
            total += size
            print("\r  encoded %d / %d" % (k + 1, len(jobs)), end="", flush=True)
    print()
    json.dump(m, open(mpath, "w"), separators=(",", ":"))
    for w in (4096, 2048):
        if a.lean and w < a.width:
            d = os.path.join(WEB, "sheets" + ("" if w == 4096 else str(w)))
            json.dump({"w": w, "h": w // 2, "files": m["files"]}, open(os.path.join(d, "manifest.json"), "w"), separators=(",", ":"))
    print("bake_sheets: %d sheets in manifest, %.1f MB this run -> %s" % (len(m["files"]), total / 1e6, OUT))
    print("Now bump SHEET_V in web/app.js if sheets already shipped, and run build_site.py.")


if __name__ == "__main__":
    main()
