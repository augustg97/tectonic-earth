"""Assemble a self-hosting static site in ../site.

The published-artifact route has a 16 MB ceiling, and base64-inlining every
texture inflates them ~33% and forces the browser to parse the whole payload
before anything renders. Served as ordinary files instead, the same build is
smaller on the wire, cached per file by the browser, fetched in parallel, and
has no size ceiling at all — which is what makes room for future detail.

Output is plain static files: drop the folder on GitHub Pages, Netlify,
Cloudflare Pages, or any web server. No build step, no dependencies.
"""
import os, shutil, json, subprocess, sys

import stamp_data_version

# ASSET BASES (WP-10, D4). `--field-base URL` and `--sheet-base URL` publish a
# site whose per-keyframe fields and world sheets live elsewhere (a GitHub
# release, an object store, a second Pages site -- see publish_assets.py):
# the URLs are stamped into index.html and ambient.html as window.FIELD_BASE
# and window.SHEET_BASE, only the manifests are copied into docs/fields and
# docs/sheets, and the repository stops carrying a gigabyte of textures per
# data revision. Without them the site is self-contained, as before.
def _arg(name):
    if name in sys.argv:
        i = sys.argv.index(name)
        if i + 1 < len(sys.argv):
            return sys.argv[i + 1].rstrip("/") + "/"
    return ""
FIELD_BASE = _arg("--field-base")
SHEET_BASE = _arg("--sheet-base")
# The pictures of 8192 (3.51) never sit in this repository: their manifest does, and the page fetches them from the map repository.
SHEET_BIG_BASE = _arg("--sheet-big-base") or "https://augustg97.github.io/tectonic-earth-maps/sheets8192/"

# Since 3.55 the smaller sets live there too, each in its folder: every bake put 350 MB into this repository's history, which stood at 9 GB.
# --sheets-here ships them with the site again.
SHEET_ROOT = "" if "--sheets-here" in sys.argv else (_arg("--sheet-root") or "https://augustg97.github.io/tectonic-earth-maps/")

# THE VALIDATORS RUN BEFORE THE DEPLOY, not after it. Every one of them is
# read-only and the whole set takes a few seconds; the alternative is finding out
# from the live site that a card lost its hedge or a label window slipped, which
# is how two of these findings were discovered in the first place. Set
# SKIP_AUDIT=1 to publish anyway -- deliberately awkward, and it says so.
if os.environ.get("SKIP_AUDIT") != "1":
    print("validators:")
    _r = subprocess.run([sys.executable,
                         os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                      "audit_all.py"), "--quick"])
    if _r.returncode != 0:
        raise SystemExit("build_site: a validator moved backwards (above). Fix it, "
                         "or move the baseline in audit_all.py in the same commit "
                         "and say why. SKIP_AUDIT=1 overrides.")
    # The keyframe-crossing storm gate (perf audit P9). ~90 s because it drives
    # the real app headless -- the stall it protects against is invisible in any
    # static check, and it silently returns the moment a new field kind misses
    # the warm-ahead pipeline. SKIP_PERF=1 skips just this one.
    if os.environ.get("SKIP_PERF") != "1":
        _p = subprocess.run([sys.executable,
                             os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                          "audit_perf.py")])
        if _p.returncode != 0:
            raise SystemExit("build_site: the crossing-storm gate failed (above). "
                             "A keyframe crossing is paying synchronous texture "
                             "uploads again. SKIP_PERF=1 overrides.")

    # THE FIELD AND CHARACTER GATES, which existed for a week as scripts nobody
    # ran. That is exactly how a change that turned Permian Pangaea from 18%
    # green to 64% went out: every metric being watched that round improved, and
    # the one that would have caught it was a file on disk. A validator only
    # protects what it is wired into.
    #
    # audit_biomes reads the shipped rainfall field directly and is fast.
    # audit_deeptime reads SHOTS, so it can only check what has been rendered --
    # it reports honestly and passes when the frames are absent rather than
    # blocking a deploy on a missing screenshot, and the round that changes the
    # climate is the round that owes it fresh ones.
    _here = os.path.dirname(os.path.abspath(__file__))
    # ...AND THE SHOTS THEY READ ARE RE-TAKEN WHEN STALE (2026-09-26). For seven
    # weeks these three audits measured files from 9 and 11 August while the
    # shader changed under them, and the Permian check "passed" on an August
    # picture. A shot older than the shader, the app or any field is no test;
    # build_site_shots re-takes those (clouds off, live path) or stops here.
    import build_site_shots
    if not build_site_shots.refresh():
        raise SystemExit("build_site: the render audits' shots could not be re-taken "
                         "(above). SKIP_AUDIT=1 overrides.")
    # audit_dem_spikes reads every shipped elevation field, so it is the one
    # that catches a source-DEM fill value reaching the screen -- which it did:
    # +10500 m in the Challenger Deep rendered as a tan desert island in the
    # Mariana Trench, and no gate in the suite objected because they all test
    # ranges and distributions and a 10 km spike is inside any range that admits
    # Everest. 22 s over 251 frames.
    for _name, _why in (("audit_biomes.py",
                         "the rainfall field no longer separates the biome classes"),
                        ("audit_deeptime.py",
                         "the deep-time map lost the character it is known for"),
                        ("audit_dem_spikes.py",
                         "a source-DEM fill value is being drawn as terrain"),
                        # audit_island_biomes tests GEOMETRY, not climate, which
                        # is why eighteen continental reference sites all passed
                        # while Cuba, Florida and the Bahamas shipped as desert
                        # on wet ground: the rain lookup's warp is sized for
                        # continents and Cuba is 1.4 degrees tall, so the sample
                        # left the island entirely. Like audit_deeptime it reads
                        # SHOTS and can only check what has been rendered.
                        ("audit_island_biomes.py",
                         "a small landmass draws a climate its field does not "
                         "give it"),
                        # audit_land_grain checks that close-zoom ground still
                        # differs by how rugged it really is, where the shipped
                        # field is too coarse to enforce it. It also self-tests
                        # before reporting, which the metric it replaced could
                        # not have survived: that one answered ~0.09 for the
                        # Alps, for a flat basin, with the detail switched off,
                        # and across a 1.66x change in render scale.
                        ("audit_land_grain.py",
                         "close-zoom ground no longer varies with its relief"),
                        # audit_island_rain guards the SOLVE where
                        # audit_island_biomes guards the shader. The rainfall
                        # solve's final anti-banding averages were unmasked, so
                        # they read the ocean's "no value here" as "zero rain"
                        # and drained every island smaller than the kernel:
                        # Kauai was delivered 1.0000 by the advection and
                        # shipped at 0.0055, the Sahara's number, so the whole
                        # Hawaiian chain drew as desert. audit_island_biomes
                        # passed it, because the render matched the field
                        # faithfully -- the field was what was wrong.
                        ("audit_island_rain.py",
                         "the climate solve is leaking island rainfall into "
                         "the ocean")):
        _q = subprocess.run([sys.executable, os.path.join(_here, _name)])
        if _q.returncode != 0:
            raise SystemExit("build_site: %s failed -- %s (above). SKIP_AUDIT=1 "
                             "overrides." % (_name, _why))

_here = os.path.dirname(os.path.abspath(__file__))   # used below also when SKIP_AUDIT leaves the block above out
WEB = "../web"
SITE = "../docs"   # GitHub Pages serves main:/docs natively

# Bump the cache-busting stamp BEFORE index.html is copied, or a returning
# viewer keeps whatever JSON their browser already has and the deploy looks like
# it never happened. See stamp_data_version.py.
stamp_data_version.stamp()

os.makedirs(SITE, exist_ok=True)
dst = os.path.join(SITE, "fields")
if os.path.isdir(dst):
    shutil.rmtree(dst)
# The "_lite" elevation copies exist only to squeeze the inlined artifact under
# its 16 MB ceiling; the site serves the full-quality textures.
if FIELD_BASE:
    os.makedirs(dst, exist_ok=True)
    shutil.copy2(os.path.join(WEB, "fields", "manifest.json"), os.path.join(dst, "manifest.json"))
    print(f"fields: manifest only; the files are served from {FIELD_BASE}")
else:
    shutil.copytree(os.path.join(WEB, "fields"), dst,
                    ignore=shutil.ignore_patterns("*_lite.webp"))

DATA_FILES = ("index.html", "ambient.html", "three.min.js", "timeline.json", "boundaries.json",
              "plates_time.json", "plates.json", "hotspots.json", "labels.json",
              "eras.json", "life.json", "art.json", "photos.json", "updatelog.json",
              # per-keyframe plate rotations for the material-coordinate texture (H2)
              "platerot.json", "platetrack.json", "slots.bin", "icefront.webp", "icefront.json",
              # screenshots for the in-app About one-pager overlay
              "about-globe.jpg", "about-map.jpg", "about-pangaea.jpg", "about-hydro.jpg",
              # the orogen atlas (WP-10 B2): app.js fetches it at boot and enables the
              # atlas terms only when it lands. Left off this list, the live site 404'd
              # it and the plains dissection was silently off (2026-09-03).
              "atlas.webp",
              # the carving (3.31): inlined for its tile arithmetic, and served as a
              # file too, because its workers are started from a URL
              "carve.js")
# THE ONE-FILE PAGE (WP-10, D5). The source is split -- index.html holds the
# markup, style.css the styles, app.js the application, and web/shaders/*.glsl
# the shaders, which check_shader.py validates and packs into shaders.js -- and
# the deployed page is the three files inlined back into index.html, so the
# site is still a single static page with no load-order or caching subtlety.
_cs = subprocess.run([sys.executable, os.path.join(_here, "check_shader.py")], capture_output=True, text=True)
if _cs.returncode != 0:
    raise SystemExit("build_site: check_shader.py failed:\n" + _cs.stdout[-2000:])
def inline_page(html):
    # the version under the title (3.46) is the newest release of the update log
    ver = json.load(open(os.path.join(WEB, "updatelog.json")))["releases"][0]["version"]
    assert html.count("<!--version-->") == 1, "version"
    html = html.replace("<!--version-->", "Version " + ver)
    css = open(os.path.join(WEB, "style.css")).read()
    tag = '<link rel="stylesheet" href="style.css">'
    assert html.count(tag) == 1, "style link"
    html = html.replace(tag, "<style>\n" + css + "</style>")
    # loader.js (the request broker and the pure time policy) must run before
    # app.js, which reads TectonicLoader/TectonicPolicy at its top level.
    for js in ("loader.js", "shaders.js", "carve.js", "carvegpu.js", "bc7.js", "app.js"):
        tag = '<script src="%s"></script>' % js
        assert html.count(tag) == 1, js
        body = open(os.path.join(WEB, js)).read()
        assert "</script" not in body, js
        html = html.replace(tag, "<script>\n" + body + "</script>")
    return html

# The ambient page (2026-09-08) reads its shaders from shaders.js too; the site
# ships no separate shaders.js (index.html has it inlined), so the page gets
# it inlined the same way -- the first build after the change would have
# shipped a page that loads a file the site does not carry.
def inline_ambient(html):
    import re
    m = re.search(r'<script src="shaders\.js(?:\?v=[^"]*)?"></script>', html)
    assert m, "ambient.html: shaders.js script tag"
    body = open(os.path.join(WEB, "shaders.js")).read()
    assert "</script" not in body, "shaders.js"
    return html[:m.start()] + "<script>\n" + body + "</script>" + html[m.end():]

for name in DATA_FILES:
    src = os.path.join(WEB, name)
    # The app degrades gracefully if a data file is missing — the sidebars just
    # stay empty — which means a copy silently dropped from this list would not
    # show up as an error anywhere. Fail the build instead.
    if not os.path.exists(src):
        raise SystemExit(f"build_site: {name} is missing from {WEB}. "
                         f"Run build_webdata.py first.")
    if name == "index.html":
        open(os.path.join(SITE, name), "w").write(inline_page(open(src).read()))
        continue
    if name == "ambient.html":
        open(os.path.join(SITE, name), "w").write(inline_ambient(open(src).read()))
        continue
    shutil.copy2(src, os.path.join(SITE, name))

# GitHub Pages otherwise runs the tree through Jekyll, which ignores files and
# folders beginning with an underscore and slows the build for no benefit.
# Photographs for the feature cards. A directory rather than a file list --
# photos.py adds to it whenever a new feature gets one, and a hard-coded list
# would silently stop shipping the new ones.
# Model-generated figures for the cards. These come out of
# "Deep Research/diagrams and illustrations/make_diagrams.py", which draws them
# FROM the same tables the app ships -- the oxygen curve is climate.py's own O2
# column, the atoll/guyot panel is the subsidence law seamounts.py applies -- so
# they cannot drift away from what the model does. Same directory-not-a-list
# reasoning as the photos below.
fsrc = os.path.join(WEB, "figures")
if os.path.isdir(fsrc):
    fdst = os.path.join(SITE, "figures")
    if os.path.isdir(fdst):
        shutil.rmtree(fdst)
    shutil.copytree(fsrc, fdst)
    print(f"figures: {len(os.listdir(fdst))} model-generated diagrams")

psrc = os.path.join(WEB, "photos")
if os.path.isdir(psrc):
    pdst = os.path.join(SITE, "photos")
    if os.path.isdir(pdst):
        shutil.rmtree(pdst)
    shutil.copytree(psrc, pdst)
    print(f"photos: {len(os.listdir(pdst))} files")

# THE IMAGERY (the Atlas port, 2026-09-07): the NASA cloud field with its
# provenance file, and the timeline preview atlas with its metadata. A
# directory copy, like photos/. The cloud JPEG must be the exact derivative
# nasa-clouds.json describes (the credit travels with the bytes), and the
# preview must have been built from the sheets this site ships -- a stale
# thumbnail shows one keyframe's world under another's age.
isrc = os.path.join(WEB, "imagery")
idst = os.path.join(SITE, "imagery")
if os.path.isdir(idst):
    shutil.rmtree(idst)
if os.path.isdir(isrc):
    import hashlib as _hl
    _prov = json.load(open(os.path.join(isrc, "nasa-clouds.json")))
    _jpg = os.path.join(isrc, _prov["asset"])
    _h = _hl.sha256(open(_jpg, "rb").read()).hexdigest()
    if _h != _prov["sha256"] or os.path.getsize(_jpg) != _prov["bytes"]:
        raise SystemExit("build_site: web/imagery/%s does not match nasa-clouds.json "
                         "(sha256 %s, %d bytes); the credit describes other bytes."
                         % (_prov["asset"], _h[:12], os.path.getsize(_jpg)))
    # the storm atlas carries NOAA's credit the same way
    _sp = json.load(open(os.path.join(isrc, "storms.json")))
    _sb = open(os.path.join(isrc, _sp["asset"]), "rb").read()
    if _hl.sha256(_sb).hexdigest() != _sp["sha256"]:
        raise SystemExit("build_site: web/imagery/storms.webp does not match storms.json; run storm_atlas.py")
    _gp = json.load(open(os.path.join(isrc, "ground.json")))
    _sb = open(os.path.join(isrc, _gp["asset"]), "rb").read()
    if _hl.sha256(_sb).hexdigest() != _gp["sha256"]:
        raise SystemExit("build_site: web/imagery/ground.webp does not match ground.json; run ground_atlas.py")
    _ip = json.load(open(os.path.join(isrc, "ice.json")))
    if _hl.sha256(open(os.path.join(isrc, _ip["asset"]), "rb").read()).hexdigest() != _ip["sha256"]:
        raise SystemExit("build_site: web/imagery/ice.webp does not match ice.json; run ice_atlas.py")
    if os.environ.get("SKIP_AUDIT") != "1":
        _pc = subprocess.run([sys.executable, os.path.join(_here, "build_timeline_preview.py"), "--check"])
        if _pc.returncode == 1:
            raise SystemExit("build_site: the timeline preview is stale (above). Run "
                             "build_timeline_preview.py, bump IMAGERY_V. SKIP_AUDIT=1 overrides.")
    shutil.copytree(isrc, idst)
    # the sea floor at one minute (3.42), in sheets of its own
    _fd = os.path.join(SITE, "floor")
    if os.path.isdir(_fd):
        shutil.rmtree(_fd)
    if os.path.isdir(os.path.join(WEB, "floor")):
        shutil.copytree(os.path.join(WEB, "floor"), _fd)
    print(f"imagery: {len(os.listdir(idst))} files ({_prov['credit']})")

# World sheets (WP-10, plan A3): optional, produced by bake_sheets.py. When
# present the deployed app plays from them instead of running the terrain
# shader per frame, and the ambient build depends on them.
# Two sets since the port's second round (2026-09-07): sheets/ is the 4096
# set the app draws from, sheets2048/ the lean set the ambient page keeps
# (and a constrained device takes). Under --sheet-base only the 4096 set's
# manifest ships and both pages fetch from the base.
for _sub in ("sheets", "sheets2048", "sheets1024"):
    ssrc = os.path.join(WEB, _sub)
    sdst = os.path.join(SITE, _sub)
    if os.path.isdir(sdst):
        shutil.rmtree(sdst)
    if os.path.isdir(ssrc) and os.path.exists(os.path.join(ssrc, "manifest.json")):
        _w = json.load(open(os.path.join(ssrc, "manifest.json"))).get("w")
        if SHEET_BASE:
            if _sub == "sheets":
                os.makedirs(sdst, exist_ok=True)
                shutil.copy2(os.path.join(ssrc, "manifest.json"), os.path.join(sdst, "manifest.json"))
                print(f"{_sub}: manifest only; the files are served from {SHEET_BASE}")
        elif SHEET_ROOT:
            os.makedirs(sdst, exist_ok=True)
            shutil.copy2(os.path.join(ssrc, "manifest.json"), os.path.join(sdst, "manifest.json"))
            print(f"{_sub}: manifest only; the files are served from {SHEET_ROOT}{_sub}/")
        else:
            shutil.copytree(ssrc, sdst)
            print(f"{_sub}: {len(os.listdir(sdst)) - 1} world sheets, {_w} wide")

_big = os.path.join(WEB, "sheets8192", "manifest.json")
if os.path.exists(_big):
    os.makedirs(os.path.join(SITE, "sheets8192"), exist_ok=True)
    shutil.copy2(_big, os.path.join(SITE, "sheets8192", "manifest.json"))
    print("sheets8192: manifest only; the files are served from " + SHEET_BIG_BASE)
else:
    SHEET_BIG_BASE = ""
if FIELD_BASE or SHEET_BASE or SHEET_BIG_BASE or SHEET_ROOT:
    stamp = ("<script>window.FIELD_BASE=%s;window.SHEET_BASE=%s;window.SHEET_BIG_BASE=%s;window.SHEET_ROOT=%s;</script>"
             % (json.dumps(FIELD_BASE), json.dumps(SHEET_BASE), json.dumps(SHEET_BIG_BASE), json.dumps(SHEET_ROOT)))
    for page in ("index.html", "ambient.html"):
        p = os.path.join(SITE, page)
        html = open(p).read()
        assert html.count("<head>") == 1, page
        open(p, "w").write(html.replace("<head>", "<head>\n" + stamp, 1))
    print("asset bases stamped into index.html and ambient.html")

open(os.path.join(SITE, ".nojekyll"), "w").close()

open(os.path.join(SITE, "README.md"), "w").write(
    "# Tectonic Earth\n\n"
    "Interactive deep-time reconstruction of Earth's surface, 1000 Ma to +250 Myr.\n\n"
    "A WebGL terrain engine interpolates per-keyframe elevation and rainfall\n"
    "fields, so coastlines migrate continuously rather than cross-fading, and\n"
    "relief is shaded per pixel. Climate (winds, moisture advection, orographic\n"
    "rain shadows, monsoons) is derived rather than painted on.\n\n"
    "## Running locally\n\n"
    "It is a static site — any web server will do:\n\n"
    "```sh\npython3 -m http.server 8000\n```\n\n"
    "then open <http://localhost:8000>.\n\n"
    "## Data sources\n\n"
    "- Paleogeography & elevation — Scotese & Wright (2018), *PALEOMAP PaleoDEMs*, CC-BY 4.0\n"
    "- Present plate motions — NNR-MORVEL56 (Argus, Gordon & DeMets, 2011)\n"
    "- Plate boundaries — Bird (2003), *PB2002*\n\n"
    "Pre-540 Ma and future frames are authored reconstructions and are\n"
    "illustrative rather than exact.\n")

total = 0
for root, _, files in os.walk(SITE):
    for f in files:
        total += os.path.getsize(os.path.join(root, f))
n = sum(len(fs) for _, _, fs in os.walk(SITE))

# EVERY FILE THE PAGES FETCH BY NAME MUST BE IN THE SITE. DATA_FILES is a
# whitelist and a whitelist drifts: web/atlas.webp was tracked, loaded by
# app.js at boot and never listed, so the deployed site 404'd it and
# uAtlasOn stayed 0 on the live page (2026-09-03). Read the literal fetch
# targets out of the pages and refuse to publish without them.
import re as _re
_missing = []
for _page in ("app.js", "ambient.html"):
    _src = open(os.path.join(WEB, _page)).read()
    for _m in _re.finditer(r"(?:fetch|LOADER\.get)\(['\"]([A-Za-z0-9_./-]+)", _src):
        _rel = _m.group(1)
        if _rel.startswith("http"):
            continue
        if not os.path.exists(os.path.join(SITE, _rel)):
            _missing.append(f"{_page}: {_rel}")
# ... and every <script src> of a DEPLOYED page: the ambient page once loaded
# shaders.js by tag while the site inlines it and ships no such file.
for _page in ("index.html", "ambient.html"):
    _src = open(os.path.join(SITE, _page)).read()
    for _m in _re.finditer(r'<script src="([^"?]+)(?:\?[^"]*)?"', _src):
        if _m.group(1).startswith("http"):
            continue
        if not os.path.exists(os.path.join(SITE, _m.group(1))):
            _missing.append(f"{_page}: <script src={_m.group(1)}>")
# ... and every per-keyframe field the app derives BY NAME from the timeline:
# e/r/m as listed, and the ten siblings (app.js FIELD_KINDS) unless the entry
# declares them absent ("no"). Five fut_XXXX_f and pre_1000_v 404'd on every
# load of the live page for weeks before anyone looked at the network log.
_tl = json.load(open(os.path.join(SITE, "timeline.json")))
_man = {m["e"]: m for m in json.load(open(os.path.join(SITE, "fields", "manifest.json")))}
_nf = 0
for _m in _tl:
    _stem = _m["e"][: _m["e"].rfind("_e")]
    for _k in ("e", "r", "m"):
        if not os.path.exists(os.path.join(SITE, "fields", _m[_k])):
            _missing.append(f"fields/{_m[_k]}")
    for _k in "wdovptbfqx":
        if _k in (_m.get("no") or ""):
            continue
        if not os.path.exists(os.path.join(SITE, "fields", f"{_stem}_{_k}.webp")):
            _missing.append(f"fields/{_stem}_{_k}.webp (not declared absent)")
        _nf += 1
    if (_man.get(_m["e"], {}).get("no") or "") != (_m.get("no") or ""):
        _missing.append(f"fields/manifest.json disagrees with timeline.json about {_stem}'s absent fields")
if _missing:
    raise SystemExit("build_site: the pages fetch files the site does not carry -- "
                     + ", ".join(_missing[:12]) + (" ..." if len(_missing) > 12 else ""))
print(f"fetch targets: every file the pages fetch by name, every script tag, and every "
      f"per-keyframe field ({_nf} derived names across {len(_tl)} keyframes) is in the site")

# THE AMBIENT PAGE CARRIES A COPY of app.js's bakeNoiseLUT (its cloud shader
# reads the same lattice and the page has no app.js). A copy drifts; refuse
# to publish one that has.
def _fn_text(src, name):
    i = src.find("function " + name + "(")
    j = src.find("\n}\n", i)
    return src[i:j + 3] if i >= 0 and j >= 0 else None
_lut_app = _fn_text(open(os.path.join(WEB, "app.js")).read(), "bakeNoiseLUT")
_lut_amb = _fn_text(open(os.path.join(WEB, "ambient.html")).read(), "bakeNoiseLUT")
if not _lut_app or _lut_app != _lut_amb:
    raise SystemExit("build_site: ambient.html's bakeNoiseLUT differs from app.js's -- copy it over")
print("ambient: bakeNoiseLUT matches app.js")
# ... and of the picture versions: from 3.37 to 3.38 the page asked for the sheets of 3.36, and a browser that
# had them kept showing them (3.39)
for _k in ("SHEET_V", "IMAGERY_V", "FIELD_V"):
    _a, _b = (_re.search(_k + r"='([^']+)'", open(os.path.join(WEB, f)).read()).group(1) for f in ("app.js", "ambient.html"))
    if _a != _b:
        raise SystemExit(f"build_site: {_k} is {_a} in app.js and {_b} in ambient.html -- make them the same")
print("ambient: sheet and imagery versions match app.js")

print(f"site/: {n} files, {total/1e6:.2f} MB (vs a 16 MB inlined-artifact ceiling)")
