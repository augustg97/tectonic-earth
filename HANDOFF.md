# Handoff — Tectonic Earth (sand, ice and river deltas 3.57; seas that travel 3.56; mountains that branch and rivers that reach the sea 3.55; fjords, small lakes and a clearer blue 3.54; one coast at a time 3.53; ambient mode by hand 3.52; twice the detail from afar 3.51; down to the ground, storms with lives 3.46; smooth time close in 3.45.1; one planet before and after loading, real deserts, woods with edges 3.45; rocks, deserts and volcanoes 3.44; mountains with a grain, river country and flat land 3.43; no bare squares 3.42.2; smooth again 3.42.1; measured colour, a real sea floor and lakes of many kinds 3.42; full detail on every Mac 3.41.1; crisp ground at every distance 3.41; crust in motion and whole skies over the poles 3.40; ice that travels, real ice and a sharp ambient page 3.39; ice at its own scale and ground that is there 3.38; close ground that keeps up 3.37; sand, coasts and fresh water to scale 3.36; mountains to scale and storms by climate 3.35; closer in 3.34; a timeline that moves without pop-in 3.33; steady close views and real ground 3.32; land carved by water 3.31; real storms 3.30; rivers, polar forests, the old sea floor and the future 3.29; ice, shallow water, sun and cloud 3.28; ground where the source has none 3.27; Cimmeria's own ground 3.26; the lost inland seas 3.25; every name on its own ground 3.24; the photoreal round 3.23; fjords and drowned river valleys 3.22; lakes in their era's sea colour 3.21; the shore: a baked waterline, water with a kind 3.20; wet coasts, forming clouds and bowed trenches 3.19; subduction, weather and varied cards 3.17; the future engine and the rain anchor 3.16; close zoom and colour 3.15; mountains 3.12–3.14; flora and fauna 3.6–3.11)

Paste this whole file as the first message of a new session.

---

## What you are working on

**Tectonic Earth** — interactive deep-time paleogeography app, 1000 Ma → +250 Myr, globe + Mollweide map.

- Repo: `/Users/augustgweon/Tectonic Plate Model` (venv at `./venv/bin/python`; do NOT move it to `~/Desktop`)
- Live: https://augustg97.github.io/tectonic-earth/ (GitHub Pages serves `main:/docs`)
- **Read `README.md` first**: §2 working rules, §5.54 this round (sand, ice, river outlets), §5.41 (world sheets from finished ground, steps that dissolve, whole deserts, rain by the record), §5.40 the one before (rocks, deserts, volcanoes), §5.39 before that (folds the crust remembers, river country, flat land), §5.38 the round before (colour, sea floor, lakes; 5.38b: speed, slow browsers, round patches), §5.37 the one before that (what a machine can do), §5.36 the one before that (tiles straight to the screen, ages that keep their ground, valleys on plains), §5.35 the one before that (crust in motion, the fitted drift, clouds, no squares), §5.34 the one before that (the travelling ice edge, real ice, the ambient page), §5.33 the one before that (ice, tiles drawn together), §5.32 the one before that (compiled carving, looking ahead), §5.31 the one before that (sand, coasts, fresh water), §5.30 the one before that (mountains to scale, storm sizes), §5.29 the one before that (closer in), §5.28 the one before that (the timeline in motion, coasts, the sea floor), §5.27 the one before that (the ground pyramid, real ground), §5.26 carved ground, §5.25 storms, §5.24 the round before that (rivers, clouds by climate, close tile, sea floor, polar rain, future), §5.23 ice, water, sun and cloud, §5.22 placeholder ground, §5.21 Cimmeria, §5.20 inland seas, §5.19 labels, §5.18 the round before (light, ground, sea, ice, rest), §5.17 fjords and rias, §5.16 the one before that (the waterline as a baked distance,
  shallow water by kind, the strand and the tidal fringe, lakes by kind), §5.15 the one before that (the
  sea's rainfall filled from the land, clouds that form and dissipate, the observed decks, trenches
  that bow), §5.14 the one before that (the Precambrian's own motion, weather, the shelf break, subduction trenches, the overlay's
  frame, the waterline, varied cards),
  §5.1b the future series (the plate engine, the future's names), §5.13 the rain anchor and the herringbone, §5.12 close zoom and colour, §5.10
  mountains (the erosion relief), §5.5 lakes, §5.6 the biota subsystem, §6 the gate and the build
  commands, §7 traps (7.167-7.171 are 3.57's, 7.165-7.166 are 3.56's, 7.162-7.163 are 3.51's, 7.159-7.161 are 3.49's, 7.157-7.158 are 3.48's, 7.154-7.156 are 3.47's, 7.150-7.153 are 3.46's, 7.148-7.149 are 3.45.1's, 7.144-7.147 are 3.45's, 7.140-7.143 are 3.44's, 7.137-7.139 are 3.43's, 7.136 is 3.42.2's, 7.133-7.135 are 3.42.1's, 7.130-7.132 are 3.42's, 7.128-7.129 are 3.41.1's, 7.125-7.127 are 3.41's, 7.121-7.124 are 3.40's, 7.118-7.120 are 3.39's, 7.115-7.117 are 3.38's, 7.114 is 3.37's, 7.111-7.113 are 3.36's, 7.109-7.110 are 3.35's, 7.108 is 3.34's, 7.106–7.107 are 3.33's, 7.105 is 3.32.1's, 7.104 is 3.32's; 7.102–7.103, 7.101, 7.99–7.100, 7.94–7.98, 7.92–7.93, 7.88–7.91, 7.83–7.87, 7.81–7.82, 7.73–7.80, 7.66–7.72, 7.57–7.65, 7.48–7.56 and 7.43–7.47 the rounds before), §9
  known limits.
- `build/taxa/SCHEMA.md` is the authoring contract for organisms.

## The latest round: sand, ice and river deltas (3.57, 2027-01-02)

README §5.54, traps 7.167-7.171. Last of the four releases from the review of 3.53. New world sheets in the map repository, new `_d` fields, a new `phan_0000_i.webp`, a new cloud picture.

- Open: foothill ribs are still too even (needs a change in the carving), the Karakoram lacks branching valley glaciers and Novaya Zemlya its fjords, Australia's red has a rounded edge near 5 Ma, some sand seas are too round, a faint blue patch in the Amazon's inner basin, the Rio Negro is brown.
- Open, arms: missing at rest between two map ages where plates move fast, and they can fade after a stop between ages.

## The round before: seas that travel (3.56, 2027-01-02)

README §5.53, traps 7.165-7.166. Third of the four releases. Open: a small soft spot at India's coast near 52 Ma until the next ground has come, a ring-shaped island beside India at 51 Ma, a lake in two tones in eastern North America near 68 Ma, and at rest near 53 Ma over India the picture still changes once.

## The round before: mountains that branch, rivers that reach the sea (3.55, 2027-01-02)

README §5.52. Second of the four releases. New world sheets, all four widths in the map repository (`sheets8192/`, `sheets/`, `sheets2048/`, `sheets1024/`, 803 MB of the 1 GB a Pages site may have).

- Open: some foothills still show parallel wrinkles close in (India, 300 and 450 Ma). The Mekong's line in the map ends 30 km before the sea, some river stubs are left near the Ganges, great deltas have one channel, the Rio Negro is brown, blue patches in the Amazon's brown mouth.

## The round before: fjords, small lakes and a clearer blue (3.54, 2027-01-02)

README §5.51. First of four releases from the review of 3.53 (https://claude.ai/artifact/5AH5iP8QeYTTY4C8DSX6Dn): 3.55 mountains and rivers, with a bake of the world sheets; 3.56 playback close in; 3.57 deserts and ice. Shaders, `carve.js`, `carvegpu.js`; no field, no sheet.

- Open: Patagonia has fewer fjords than it should; the edge beside the snow at 450 Ma (180 W 62 S) is softer and still there.

## The round before: one coast at a time (3.53, 2027-01-02)

README §5.50, trap 7.164. Two shaders, `index__TFRAG` and `index__LFRAG`. Open: small turquoise specks in the Tethys (110 to 70 Ma) and faint outlines of old lakes over India near 46 Ma in fast playback.

## The round before: ambient mode by hand (3.52, 2027-01-01)

README §5.49. `ambient.html` only. Left out after about 190 measured runs: putting the deep sea's fine ground after the land's in fast playback (no gain worth the softer sea).

## The round before: twice the detail from afar (3.51, 2027-01-01)

README §5.48, traps 7.162-7.163. Last release of the speed plan. New: `web/bc7.js`, `build/bc7_test.js`, `build/natural_coast.py` and `web/natural_coast.json`; 247 height maps and everything derived from them; the world sheets of 8192 x 4096 in [tectonic-earth-maps](https://github.com/augustg97/tectonic-earth-maps) (`sheets8192/`), only their manifest here. A bake of the sheets: `bake_sheets.py --width 8192 --lean --quality 78` on a Mac, the large set pushed to that repository first, then the release here. Changing `SHEET_V` alone is not enough there: the files keep their names, and pages still open on the old release read the new pictures.

- Open: small straight bits close in at 50 Ma (the flats west of Australia, a depth line of the map) and 100 Ma (48 W 21 N); `?gpucut=1` leaves `_pyr.busy` set after a view is whole; the repository here holds about 9 GB, so the smaller sheets should move to the map repository before the next bake.

## The round before: a clean zoom (3.50, 2027-01-01)

README §5.47. Third release of the speed plan.

## The round before: no more waiting for the card (3.49, 2027-01-01)

README §5.46, traps 7.159-7.161. Second release of the speed plan, and the fix for browsers without WebAssembly (the M5 Max): `web/carvegpu.js` cuts the valleys as WebGPU compute. Any change of `carve.c` has to be made in `carve.js` and `carvegpu.js` too; `build/carve_test.js` and `build/carvegpu_test.js` compare them. Still open: at 10 Myr/s close in the ground comes 5 to 12 Myr late. An age needs 300 to 480 tiles and about 3 s and is begun 2 s ahead; the cap of four tiles a frame holds in 80% of the frames (16 a frame brings it to 3 Myr late, at 41 frames a second in place of 48).

## Two rounds before: faults and memory (3.48, 2027-01-01)

README §5.45, traps 7.157-7.158. First of the four releases of the speed plan (https://claude.ai/artifact/N4FiPBB99kxuyzcqsXXLSt): 3.49 no more waiting for the card, 3.50 a clean zoom, 3.51 sharper whole-globe pictures from a second repository. `app.js` and `loader.js` only.

## The round before: water and woods, drawn out (3.47, 2027-01-01)

README §5.44, traps 7.154-7.156. `index__FRAG` only (`drawn()`, the lakes, the shelf block, the carbonate banks, `stip`, woods with an edge). No field, no sheet.

- Open: the world sheets hold the lakes of 3.45 (see §5.44). The repository is 8.7 GB, so the next bake should be the last for a while, and with whatever size of sheet the speed plan settles on.

## Before that: down to the ground, and storms with lives (3.46, 2027-01-01)

README §5.43, traps 7.150-7.153. New: `build/close_atlas.py`, `web/imagery/close.webp` and `.json`; levels 5 and 6 in `carve.c` and `carve.js` (rebuild the compiled copy after any change, and change `CARVE_V`).

- All thirteen improvements of the list approved on 2026-12-31 are built.
- Open: the sea floor and the clouds hold nothing finer than 2 and 10 km, so both are soft at the closest zoom. Real cloud pieces (GOES, 0.5 to 1 km) would do for the sky what `close.webp` does for the ground.
- Open: the edge of the desert at 300 Ma runs almost straight for some 1,500 km, and the closest views show the sea floor soft beside sharp land.
- Open: a single freeze of 0.2 to 0.6 s, seen mostly with the Mac Studio's memory full; in Chrome's graphics process (README 5.43).
- Open: a pale area round the island at 450 Ma, 20 E 20 S.
- Open: about 46 to 43 Ma the land beside India smears sideways where it is drawn together, and the closing sea stands in two places (see 3.45.1).

## Before that: smooth time, close in (3.45.1, 2027-01-01)

README §5.42, traps 7.148-7.149. Code only (`web/app.js`, `index__TVERT`, `index__TFRAG`): no field or sheet changed. Next is 3.46, a closer zoom (about 100 m a cell).

- The lattice of tile places is made on demand from level 5 on (`latAt()`), ready for levels 6 and 7. `PYR_TOP` 7 and `ZOOM_IN` 1.05 worked as a trial.
- Test steps in age on a page that has been used for a while. A fresh page has let nothing go and hides faults of waiting.
- Open: between 50 and 45 Ma the closing sea beside India is drawn in two places that fade into each other, because the two maps put it some 200 km apart.
- Single long frames in a hidden browser pane are not the page's. Time playback in a Chrome of its own, old and new build in turn.

## The round before: one planet before and after loading (3.45, 2027-01-01)

README §5.41, traps 7.144-7.146. Fourth of the five releases of the list (items 8, 10, 12). Next is 3.46, a closer zoom (about 100 m a cell).

- New: `build/record_rain.py`, `build/desert_atlas.py`, `web/imagery/desert.webp` and `.json`. Gone: `_newlook.glsl`, `uOld`. All sheets baked anew (`SHEET_V`), `_r`, `_d` and `_g` of the ages that `record_rain.py` names changed (`FIELD_V`).
- **A change to FRAG, GRFRAG, the carving or the fields wants a new bake** (`bake_sheets.py --lean`, then `build_minis.py` and `build_timeline_preview.py`), or the globe changes its face again when the close ground comes.
- The order for a rebuilt `_r`: `warm_rain.py`, `record_rain.py`, `river_field.py`, `rock_map.py`.
- Open: a jump to a far-off age at close range still takes 2 to 4 s to sharpen. The ages next to the one on screen are not made in advance. Not tried on the M5 Max.

## Two rounds before: rocks, deserts and volcanoes (3.44, 2026-12-31)

README §5.40, traps 7.140-7.142. Third of the five releases of the list (items 5, 7, 11). Next is 3.45: plants, coasts and new world sheets (items 8, 10, 12), then 3.46, a closer zoom.

- New: `build/rock_map.py` and the field `_g` (251 files). It reads two tables from `build/cache/rocks/` (not in git; the addresses are in the script) and stops if the salt table is missing. `STK_H` is 2816 now.
- A rebuild of any `_e`, `_r`, `_t` or plate file wants `rock_map.py` run again for that age and all younger ones.

## The round before: mountains with a grain, river country, flat land (3.43, 2026-12-31)

README §5.39, traps 7.137-7.139. Second of the five releases of https://claude.ai/artifact/3nqhzuYCiB8CJM6HfrzaTB (items 3, 4, 6). Next is 3.44: rocks (a map of rock types per age), deserts by wind and lost water, volcanic country.

- New: `build/belt_memory.py` and the field `_b` (251 files). Changed: `carve.js`, `carve.c` and its WebAssembly (`CARVE_V` 20261231-3431), `FRAG`, `TVERT`, `TFRAG`, `_motion.glsl`, `app.js`, `build_site.py`. `FIELD_V` is 20261231-340 still: no older field changed, and `_b` is new.
- A rebuild of any `_t`, `_e` or plate file wants `belt_memory.py` run again for that age and all younger ones.
- Open: the world sheets still hold the look of 3.39 (see 3.42), so from far away the new ridges and river belts are not there. Not run: `audit_biomes`, `audit_perf`, `audit_label_plate`. Not tried on the M5 Max.

## The round before: no bare squares (3.42.2, 2026-12-31)

README §5.38b, trap 7.136. August saw pale and grey squares in close views of 3.42.1. Changed: `app.js` only (`_deepRoom()`, `_pageFree()`, `_batchRun()`, the path for failed workers).

## Before that: smooth again (3.42.1, 2026-12-31)

README §5.38b, traps 7.133-7.135. August's asks: land that popped and flickered while time ran, clouds that came and went, lag in general, an M5 Max that still took minutes, and round brown patches at 242 Ma.

- Changed: `app.js` (`_tileOver()`, `_oldRefs()`, `_afloat()`, `skyStep()`, `miniAhead()`, `_pyr.slow` and plain tiles), `carve.js` (a smaller parcel, `CARVE_V` 20261231-3421), `FRAG`, `GRFRAG`, `SKYFRAG`. No field changed, no sheet baked.
- **Not confirmed on the M5 Max itself.** `?perf=1` says SLOW and why when a browser has no WebAssembly.

## Before that: measured colour, a real sea floor, lakes (3.42, 2026-12-31)

README §5.38, traps 7.130-7.132. The first of five releases from the list August approved whole ("Build all thirteen"): https://claude.ai/artifact/3nqhzuYCiB8CJM6HfrzaTB . Next: 3.43 mountains, rivers and flat land; 3.44 rocks, deserts and volcanic country; 3.45 plants, coasts and new world sheets; 3.46 a closer zoom. August approves each release.

- New: `build/sea_floor.py`, `build/ground_color.py` and `.npz`, `web/imagery/floor_e/_n/floorlib.webp`, `web/floor/`, `web/shaders/_newlook.glsl`. Changed: `FRAG`, `GRFRAG`, `LFRAG`, `AFRAG`, `_air.glsl`, `app.js`, `ambient.html`, `build_site.py`. No field changed, no sheet baked.
- **Sheets are still 3.39's, recoloured by `_newlook.glsl`.** The bake planned for 3.45 must take `_newlook.glsl` and `uOld` out.
- **Known:** relief on the floor is lit more strongly than it is, as in every such picture. Flat ground beside some coasts shows straight-edged patches close up (item 6, 3.43). Cold northern ground is one flat olive.
- **Made in a cloud session** and measured in the Mac's browser pane. `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: full detail on every Mac (3.41.1, 2026-12-31)

README §5.37, traps 7.128-7.129. August's ask: detail that took very long on an M5 Max and came only in regions, while an M3 Pro was fine.

- Changed: `app.js` (`MACHINE`, `_cardProbe()`, `_poolCount()`, `pairWhole()`, the `?perf=1` report), `loader.js` (a stall limit in place of a time limit), `carve.js` (the probe). No field, sheet or shader changed. `CARVE_V` 20261231-3411.
- **Not confirmed on the M5 Max itself.** If it is still slow there, the `?perf=1` report from it says which of machine, network or drawing it is.

## Earlier: crisp ground at every distance (3.41, 2026-12-31)

README §5.36, traps 7.125-7.127. Asks of August's: no gap when the globe is turned while time runs or just after, no fuzz in motion, no stall on a zoom, and land that looks detailed from far out.

- New: `web/shaders/index__TVERT`, `index__TFRAG`, `index__FWFRAG`. Changed: `app.js` (the stack of pages, refs, `pyrWindow()`, `pumpRoll()`, `_bareFirst()`, `_cloudsApart()`), `carve.js` (one slab a tile), `FRAG` (valleys on plains, patchwork of deserts), `LFRAG`. No field changed, no sheet baked.
- **Sheets are one look behind.** They hold the ground of 3.40; tiles cover them everywhere within a second or so. The flat map and the ambient page still show the sheets. The next bake brings both up.
- **Known:** each new age needs its ground made again, 600 to 900 tiles in a close view, about 4 s; until then the older age's shows. The stack takes about 870 MB of graphics memory on a machine with twelve cores or more, 160 MB on a small one.
- **Made in a cloud session** and measured in the Mac's browser pane (rig in the project's `tools-mac/rig.js`). `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: crust in motion, whole skies over the poles, no squares (3.40, 2026-12-31)

README §5.35, traps 7.121-7.124. Asks of August's: the star at the poles, clouds that hug or avoid coasts, squares that lag in a pan, and land that moves, merges, crumples and parts naturally at any speed, close in too.

- New: `web/shaders/_motion.glsl`, `index__MVFRAG`, `index__SKYFRAG`, `build/drift_fit.py` and its `drift_fit.json`. Changed: `FRAG`, `VERT`, `LFRAG`, `CFRAG`, `AFRAG`, `ACFRAG`, `app.js`, `ambient.html`, every `_v` but the oldest. `FIELD_V` 20261231-340; no sheets baked.
- **After a rebuild of any `_v` or `_e`, run `drift_fit.py`** (four at once with `--part k/4`, then `--gather`; about 12 minutes for all).
- **Known:** the drift still draws 5 to 12 % of land twice, mostly seas that come and go. The ambient page loads the height maps too now, about 400 KB an age, at 1024 wide.
- **Made in a cloud session** and measured in the Mac's browser pane. `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: ice on the move, real ice, a sharp ambient page (3.39, 2026-12-31)

README §5.34, traps 7.118-7.120. Three asks of August's: ice that moves to the equator and back in playback, ice that looks real with cracks in proportion, and an ambient mode that is not blurry.

- New: `build/build_icefront.py` (`web/icefront.webp`, `.json`), `build/ice_atlas.py` (`web/imagery/ice.webp`, `.json`), `web/shaders/_icefront.glsl`, `_iceshare.glsl`. Changed: `ice_field.py` (all 251 `_i` rebuilt), `FRAG`, `LFRAG`, `GRFRAG`, `AFRAG`, `ACFRAG`, `app.js`, `ambient.html`, `build_site.py`.
- All world sheets, small sheets and the preview were baked again. `SHEET_V`, `IMAGERY_V`, `FIELD_V` 20261231-339, in `app.js` and in `ambient.html`.
- **After `ice_field.py`, run `build_icefront.py`,** or the globe in motion shows the old edge.
- **Known:** the way the edge travels inside an interval is illustrative; the record gives the keyframes. A 4096 sheet is still wider than a pixel at the middle of a large screen in the ambient page.
- **Made in a cloud session** and measured in the Mac's browser pane. `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: ice, and ground that is there (3.38, 2026-12-31)

README §5.33, traps 7.115-7.117. Two asks of August's: ice that looks real and is in proportion, and no visible lag on a zoom or a drag.

- Ice: `FRAG`, `build/ice_field.py`, `build/present_ice.py` (new) and its `present_ice.json`, `ice_audit.py` (same constants as the shader; 0 of 25 ages outside the record). All 251 `_i` maps are 1024x1024, the small-field stack 1024x2048. All world sheets, small sheets and the preview were baked again; `SHEET_V`, `IMAGERY_V` 20261231-338.
- Speed: `app.js` (`_batchRun`, `_pyrTrim`, `pyrWindow`), `carve.js` (`keepPar`, `readPar`), `GRFRAG` reads one picture of cells. `CARVE_V` 20261231-338a.
- **Known:** the outlines of ice before today are reconstructions; only their areas come from the record. At 330 Ma sea ice in a narrow strait looks soft.
- **Made in a cloud session** and measured in the Mac's browser pane. `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: close ground that keeps up (3.37, 2026-12-31)

README §5.32, trap 7.114. Two asks of August's: less pop-in on a zoom and a drag, and a close button that stays put while a card scrolls.

- `carve.c` (new, compiled into `carve.js` by `build_carve_wasm.py`, needs clang), `carve.js`, `app.js` (the ground pyramid), one packed pass in `FRAG`, cards in `index.html` and `style.css`. No sheet was baked: the look did not change. `CARVE_V` 20261231-337b.
- **After a change to `carve()` or `pack()` in `carve.js`,** make the same change in `carve.c`, run `build_carve_wasm.py`, then `node build/carve_test.js`.
- **Known:** a very fast zoom still shows the level below for a second or two. On a machine without WebAssembly SIMD the carving runs at its old speed.
- **Made in a cloud session** and measured in the Mac's browser pane. `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: sand, coasts, fresh water, Madagascar (3.36, 2026-12-31)

README §5.31, traps 7.111-7.113. Six asks of August's: deserts, coastlines, lakes and rivers to scale, lakes that ran into the sea, strips of land offshore, Madagascar's label.

- `FRAG` (`ergToday`, `shoreRough`, `mouthKm`, `shoreZ`, rivers, lakes, drowned valleys), `LFRAG` (what is carried), `features.py`, `biota.py`, `feature_art.py`, `labels.json`, `life.json`, `art.json`. All 251 world sheets, the small sheets and the preview were baked again; `SHEET_V` and `IMAGERY_V` 20261231-336. No field changed.
- **Known:** the false lakes along old shores are cleared in the drawing and still stand in the `_w` files. A few slim ones remain more than 20 km inland and read as lagoons.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## The round before: mountains to scale, storm sizes (3.35, 2026-12-31)

README §5.30, traps 7.109-7.110. August found mountains out of proportion up close and storms all one size.

- `carve.js` (table `P`, `reliefOf`), `CARVE_V` 20261231-335, `FRAG` (carved light, drowned valleys, carving inputs), `CFRAG` (`storms`), `app.js` (`_pyrHold`, level 4 in a fresh window, `exag`). New: `build/carve_scale.py`, which prints our slopes over the real ones; run it after any change to `carve.js`.
- No field or sheet changed.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Earlier: closer in (3.34, 2026-12-31)

README §5.29, trap 7.108. Item 8, the last of the approved nine.

- `app.js`: `ZOOM_IN` 1.16, `PYR_TOP` 4. `carve.js`: `LEVELS` 4. `GRFRAG`, `CFRAG` (`cloudFine`), `FRAG` (`trTapS`, shelf edge, lake margins). No field or sheet changed.
- Tested on August's Mac: zooming in from 2.9 to 1.16 is sharp 0.6 s after it stops, a drag at 1.16 stays sharp throughout, slider moves at a median 4 ms a frame, tilted views clean.
- **Known:** dark flat patches with firm edges in some dry lake basins (15 E, 28 S at 100 Ma); not the lake rim, the real ground or the carving. After a slider move at 1.16 the ground takes about a second to sharpen.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## The round before: the timeline in motion (3.33, 2026-12-30)

README §5.28, traps 7.106-7.107. Items 5, 6, 7 and 9 of the approved nine (coasts and lakes, deserts, snowball ages, the sea floor), and August's report that detail popped out and old textures in whenever the slider moved.

- `app.js`: "THE TIMELINE IN MOTION". New files: `web/platetrack.json`, `web/slots.bin`, `web/sheets1024/`, from `build_platetracks.py`, `build_slotpack.py`, `build_minis.py`. `APP.motion()`.
- Fields: `_w` of every age (shelf and coast distances), `_e` and `_w` at 0 Ma from the survey (`present_coast.py`, which must be run after any rebuild of phan_0000_e or _w).
- All 251 world sheets baked afresh, with the small sheets, the lean set and the timeline preview.
- Tested on August's Mac (Apple M5 Ultra): slider moves at 5 to 130 Myr/s and playback at 3 and 10 Myr/s, from zoom 1.5 to 2.9, at a median 4 to 5 ms a frame, with no old picture at any point. Above about 20 Myr/s the colours and coasts come from the small sheets (40 km a pixel) and sharpen about half a second after the slider stops.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## The round before: steady close views, real ground (3.32, 2026-12-30)

README §5.27, trap 7.104. August found the close views unusable for moving about, and that went ahead of the rest of 3.32.

- `app.js`: "THE GROUND PYRAMID" replaces the close tile and `pumpCarve`. `APP.pyramid()` replaces `APP.tile()` and `APP.carve()`. `LFRAG` draws every close view, moving or still.
- New: `build/ground_atlas.py`, `web/imagery/ground.webp` and `.json`, `web/shaders/index__GRFRAG.frag.glsl`; shadows and haze in `FRAG`.
- On August's Mac (Apple M5 Ultra, 2048x1536): a pan at close zoom stays sharp the whole way with no step over 50 ms; a zoom from half the globe to 1.4 has carved ground everywhere throughout and full detail about a second after it ends; a new place or age is covered in 1 to 2 s and complete in 3 to 6. No slower machine was timed.
- No field or sheet changed.
- **Next, the rest of the approved nine:** lakes, inland seas and coasts (blocky islets at river mouths; at 420 Ma stepped shelf edges with a white thread along them, 40 W 10 N; the hard tooth of coasts drawn from 10 km data); then deserts, plant cover, closer zoom, the sea floor (stray dark strokes at 185 Ma, 60 E 20 S).
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Two rounds before: land carved by water (3.31, 2026-12-30)

README §5.26, traps 7.102-7.103. Items 1-2 of the third review, the road to Google Earth's realism (https://claude.ai/artifact/3e1bDATv7ne5rwpFyXFH26). August approved all nine in order: 3.32 is real satellite ground, natural colour and light, lakes and coasts; 3.33 is deserts, plant cover, closer zoom, the sea floor.

- New: `web/carve.js` (the carving, in workers), `build/carve_test.js` (its checks), `pumpCarve` and friends in `app.js`, `carveAt()` and the `uCarveIn` pass in `FRAG`. `APP.carve()`, `?carve=0`.
- Bump `CARVE_V` in `app.js` with every change to `carve.js`: the workers fetch it by that stamp.
- Timed on August's Mac (Apple M5 Ultra, 2048x1536): valleys show about 1.3 s after the view rests, a close view is sharp in 6 to 9 s, and one of nine places had a step over 80 ms. Looked at there: 1000, 900, 640, 500, 300, 240, 185, 90, 35 and 0 Ma, 150 and 250 million years ahead.
- Seen and left for 3.33: ruled dark lines and a stepped dark edge at 500 Ma (150 E, 58 S), and the bare ground of the 640 Ma Snowball broken into worm-shaped spots (80 W, 17 N). Both are older than this round.
- No field or sheet changed. The far view is as it was, so the drawn gullies of §5.10 are still in the sheets.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Before that: storms that were real (3.30, 2026-12-30)

README §5.25, trap 7.101. The formula cyclones of 3.29 are gone. `build/storm_atlas.py` cuts sixteen real ones from NOAA's GOES archive into `web/imagery/storms.webp`; `storms()` in `CFRAG` draws them. No sheet or field changed.

## Before that: rivers, polar forests, the old sea floor, the future (3.29, 2026-12-30)

README §5.24, traps 7.99-7.100. Items 4-8 of the second planet review, which is now all built.

- New: `build/river_field.py` with `present_rivers.json` (rivers in the alpha of `_d`), `build/warm_rain.py` (`_r`), `build/map_seams.py`, `build/old_floor.py`, `build/flat_plates.py`, `build/future_ground.py` (all `_e`). Each edits the shipped fields once and keeps its marks in `build/*.json`; `--check` lists what is due. They read `--ages A,B` with a space.
- After a rebuild of an `_e`: `ground.py`, `map_seams.py`, `old_floor.py`, `flat_plates.py` or `future_ground.py`, `rederive_fields.py --ages ...`, `river_field.py --ages ...`, `ice_field.py`.
- `app.js`: the close tile (`APP.tile()`, `?tile=0`); the river thread overlay is gone.
- Changed: every field but `_t _q _m _o _v _p`, the future's `veg` in `climate.py`, both sheet sets, the preview.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it, and no frame was timed on a real GPU. Look there first at the close tile: it draws the full shader in strips, one a frame, about 100 of them after each stop.

## Before that: ice, shallow water, sun and cloud (3.28, 2026-12-30)

README §5.23, traps 7.97-7.98. Items 1-3 and the accuracy list of the second planet review (https://claude.ai/artifact/RfbCBTTG6oTnfVuPvXP3T5).

- New: `build/ice_field.py` and the `_i` field (all 251), `build/present_ice.json`, `build/dry_basins.py`, `build/tibet.py`. To move an ice sheet: `CENTRES`. To change how much ice there is: `LAND_ICE`, `SEA_ICE`.
- Changed: `_e _d _x _w _f` at 15-40 Ma (Tibet), `phan_0000_w` and `_wold`, the climate table at 628-662 Ma, both sheet sets, the preview.
- `ice_audit` passes at 25 of 25, so its baseline is 0 now (it allowed one).
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it, and no frame was timed on a real GPU. The terrain shader gained the ice cells and shallow floor; the sheets carry both, so only the sharpen at rest pays for them.

## Before that: ground where the source has none (3.27, 2026-12-29)

README §5.22, traps 7.95-7.96.

- New: `build/ground.py` redraws placeholder coasts, shelves and plains at all 171 keyframes from 150 to 1000 Ma. 240, 205, 200 and 180 Ma take their margins from the keyframes either side (`BORROW`); everywhere the coast and shelf edge wander (`COAST`, `BREAK`, by age in `WARP`), and featureless ground gets low relief.
- It runs on the shipped fields, last of all. After any rebuild of an `_e` in that range run it again; `ground.py --check` lists what is due.
- `build/shelf_edge.py`: a hollow on the shelf that never passes -330 m no longer gets a shelf break round it. `_w` blue re-baked for 260-540 Ma only.
- Changed at those ages: `_e _d _x _w _f` (and `_r` at the four borrowed ages), both sheet sets, the preview, labels and life cards. `_t _q _m _o _v _p` are as shipped.
- **Made in a cloud session.** `audit_biomes`, `audit_perf` and `audit_label_plate` did not run on it.

## Before that: Cimmeria's own ground (3.26, 2026-12-29)

README §5.21, trap 7.94.

- New: `build/cimmeria.py` gives the Cimmerian ribbon one crust-fixed landscape over the 14 keyframes 245-180 Ma; the source drew a flat lens at several of them. To change a belt: `HIGHS`, `LOWS`. To change how much is dry: `DRY`.
- Changed at those ages: `_e _r _d _x _w _f`, both sheet sets, the preview, and the names around the ribbon. `_t _q _m _o _v _p` are as shipped.
- `inland_seas.settle()` takes `both=True` for ground that rises as well as sinks.
- The Kunlun Belt's anchor moved from (90, 36) to (88, 37), onto Asia's side.
- **The checks that needed the Mac ran there on 3.25:** `audit_biomes` passes (Spearman 0.863 for the solve, 0.988 as shipped; its last step needs `build/cache/rain_anchor.npz`), `audit_perf` passes with 0 uploads at a crossing. `audit_label_plate` had 2 findings, both names on the right plate whose cards mention another continent; both are in its ACCEPTED list now. At 280 Ma `audit_biomes` samples today's coordinates, so it says nothing there.

## Before that: the lost inland seas (3.25, 2026-12-29)

README §5.20, traps 7.92-7.93.

- New: `build/inland_seas.py` floods the Eromanga, Trans-Saharan, West Siberian, Turgai, Bitter Springs and Nama seas from outlines in present-day coordinates. `epeiric.carve()` calls it, and so do the Precambrian builders after `handoff_blend`. To add a sea: an outline and a curve in its `SEAS`.
- 30 keyframes changed (35-125, 540-555, 780-810 Ma): `_e _r _d _x _w _f`, both sheet sets, the preview. `_t _q _m _o _v _p` are as shipped: they come from the plate motions.
- `rederive_fields.py` and `build_foreland.py` now run without pyGPlates and keep the shipped plate-derived channels.
- **Made in a cloud session, on a branch:** flooded into the shipped fields. A rebuild from `data/` floods before the mountain relief is added, so its coasts will differ in detail. `audit_biomes`, `audit_perf` and the label plate check did not run.
- **Open:** the older seeded seas in `epeiric.py` still have the round-falloff shores (MODEL-GAPS).

## Before that: every name on its own ground (3.24, 2026-12-29)

README §5.19, traps 7.88-7.91.

- New: `build/label_place.py` (decides every past position), `build/crust_frame.py` (present to past and back, from shipped files), `build/label_tracks_ref.json`, `build/audit_label_home.py` (in the gate). `snapLabel` is gone from `web/app.js`; `labelPos()` draws the track.
- To add a name: a present-day coordinate in `features.LABELS`. Water between continents goes in `label_place.GAPS`, a ridge in `RIDGES`. Then `build_labels()`, `build_life()`, `audit_label_home.py`.
- **Made in a cloud session.** The future halves of the tracks are the shipped ones. On the Mac, run `build_labels()` once with `data/` present and compare: the past should agree within about a degree and the future should be unchanged but for Pangaea Proxima and the Atlantic, Indian and Pacific names. `audit_label_plate` needs pyGPlates and did not run.

## Before that: the photoreal round (3.23, 2026-12-28)

All eight suggestions of the planet review plus its accuracy list. README §5.18, traps 7.83-7.87.

- New: `web/shaders/_air.glsl` (`/*@air*/`), `HVERT/HFRAG`, `uAir`, `uEpoch`, `coverAt()`, the `bareG` block, `seamFbm/seamNoise`, `refineWanted()`.
- New build steps, already run on the shipped fields: `build_seams.py` (G and B of `_p`, after any `_p` rebuild) and `rain_soften.py` (called by `bake_rain.py` and `build_fields.export()`; by hand it softens each shipped file once, `web/rain_soft.json` remembers). Drainage and lakes were NOT rebuilt on the softened rain (that needs the Mac); they still follow the old boxes where those showed.
- Built with `DATA_V` 20261229-0357 or later (see docs/index.html). `FIELD_V`, `SHEET_V` and `IMAGERY_V` bumped; both sheet sets and the preview re-baked. The 2048 set is the 4096 render averaged down, not a second render.
- **Made in a cloud session, on a branch.** Same limits as 3.22: no `data/`, no real GPU, no Google Chrome, so `audit_biomes`, `audit_perf`, the label plate check and the shot-reading audits did not run, and no frame was timed on a real GPU. In software the live shader costs 2% more than 3.22 at the present, 7% at 100 Ma and 11% at 850 Ma (same view, both pages side by side). On the Mac: `python audit_all.py`, `audit_perf`, and look at sharpen-at-rest on the 5K display.
- **Open:** the ranges' own relief is unchanged (a rebuild of `relief.py`'s finest band would beat softening its shading); sources for bank and reef strength by age are a table by hand (MODEL-GAPS).
- **Seen once, older than this round:** after `CORE_PATIENCE` (6 s) a pair binds with whatever has arrived, and a `_w` still missing leaves the previous world's `_w` bound. Since 3.20 that field holds the coast, so for a moment on a very slow machine another age's shore and lakes are painted over the new one. Binding a neutral `_w` there would end it.

## Before that: fjords and drowned river valleys (3.22, 2026-12-28)

The user: "let's do the fjords and drowned river valleys", with a general review of the planet across
its timeline (a separate document, not in the repo). README §5.17, traps 7.81-7.82.

- `build/drown_guide.py` writes a guide into the ALPHA of every `_w`; `drownedKm()` in `index__FRAG`
  draws the network from it, over finished ground. Heights, coast distance and climate are untouched.
- `FIELD_V='20261228-322'`, built with `DATA_V` 20261228-2314 or later (see docs/index.html). Sheets and preview not re-baked: the globe zoom is unchanged (measured).
- **Made in a cloud session, on a branch.** It had no `data/`, no Mac GPU and no Google Chrome. So
  these did NOT run: the label plate check, `audit_biomes`, `audit_perf` and the shot-reading audits
  (`audit_deeptime`, `audit_island_biomes`, `audit_land_grain`); `docs/` was built with
  `SKIP_AUDIT=1` (which crashed on an undefined `_here`; fixed). Run `python audit_all.py` and look at Norway on the Mac before or after the merge.
- **Open:** the inlets are generated, not surveyed; no bathymetry behind a click.

## Two rounds before: the shore (3.20, 2026-11-09)

The user, on the live 3.19: "I really like how much we've improved our mountains, deserts, etc., but
can we improve our coastlines to make them look less flat and a bit more realistic? There is some good
shading/coloration that adds detail to the coasts, but let's see if we can make improvements to the
coasts to make them more photorealistic. And I think we can make our lakes/freshwater more realistic
in general. Let's be sure not to lose the detail and realism that we've added so far." README §5.16,
traps 7.73-7.78.

- **The waterline is a baked distance.** The Phanerozoic fields carry a terrace at exactly sea level
  (code 128, +0.12 m; 80,895 texels at 0 Ma), so the zero contour was a polyline through texel
  centres and 3.17's warp flooded pools into it. `build/coast_edge.py` writes the signed distance to
  a coast smoothed over 15 km into the GREEN of every `_w` (lossless; R and B untouched; islands,
  straits, inlets and necks protected; `bake_lakes.py` and `bake_present_lakes.py` call it, so a
  lake re-bake keeps it). `shoreZ()` in `index__FRAG` decides the side from it near the coast and
  from the heights elsewhere, at a truly warped point. `?wline=0` is 3.17's; `?shdbg=1` draws it.
  The dry-basin flag is now code 255 alone, written one texel wider (7.77).
- **Shallow water by kind** (`?shore=0`): the two near-white depth bands are a bottom return set by
  the water (warm and clear: turquoise; cold or muddy: green; enclosed: dark), and surf is a thin
  line by distance, not a band by depth.
- **The shore** (`?beach=0`, `?shaa=0`): a strand, a tidal fringe (marsh, mangrove), sabkha, and an
  antialiased waterline -- all by DISTANCE to the waterline (7.76).
- **Lakes by kind** (`?lake=0`): dark clear water, green warm water, turquoise brine with a salt
  rim, rock flour, ice; depth as attenuation, no rings. River threads stop at a lake (`app.js`).
- Timing: inside noise (four interleaved repeats, three close-ups, 9-10 ms both ways).
- **3.21 (2026-11-10), the user on the live 3.20 at 1000 Ma:** "the lakes are too dark - let's make
  these somewhat consistent with other bodies of water as they change color over time, accounting
  for size/reflection differences." The lake's base colour is now the era's own sea hue and shallow
  tone (`uSeaTint`), slightly greener for fresh water, with the deep tone scaled by lake size (two
  rings of the lake field; a pond ~0.7 of an inland sea). The kinds are departures from that base.
  README 5.16 (last paragraph but two), trap 7.80. Sheets re-baked; fields unchanged.
- **Seen, not touched:** the Sahel's ruled edge and straight-sided biome steps in some deep-time
  interiors (100 Ma North America): the palette's khaki-to-forest step (5.15's open item).
- **Open:** (fjords and rias: done in 3.22) the protected
  features keep the field's own stairs; present-day lake depth is a distance from shore.

## The round before: wet coasts, clouds that form, trenches that bow (3.19, 2026-09-26)

The user, on the live 3.18: "much better, but the clouds by africa above, and the US east coast, look
odd - can we make these more natural and photorealistic and address similar errors? and our ocean
trenches are an improvement but still look unnaturally straight and symmetrical - let's improve those
as well". README §5.15, traps 7.66-7.72.

- **The orange coastal strip** in their US screenshot was rain, not clouds: the sea stored zero and
  every reader near a coast (bilinear, blur, the moisture warp) averaged it in. `build/rain_fill.py`
  fills the sea from the land by pull-push, in both writers; all 251 `_r` re-baked (`bake_rain.py`,
  ~65 min). The plumes, which had used the zero as their offshore fade, take `landRing` instead.
  `_d`/`_w`/`_e` were NOT re-derived: they read land values only (bilinear upsampling excepted), so a
  future full rebuild will differ in a ~15 km coastal strip, by design. `rerender_rain.py` is retired.
- **Clouds** (`index__CFRAG`): renewal by threshold (form from cores, dissipate from edges; union, no
  cross-fade); climate modulates cover by threshold, not optical depth; an analytic stream function
  (the brick pattern was a finite difference of texture-filtered noise); orographic cloud anchored to
  its slope; decks textured with the observed stratocumulus (fixed source bands off Peru and
  California, two dissolving tilings). Calibrated so global cloudiness is within 4% of 3.18.
- **Trenches** (`index__FRAG`): flat floor, terraced landward wall, festoons with cusps, segment
  steps, depth saddles, a separate bending-fault set, everything keyed at a landward foot point on the
  overriding plate; band-edge rules so nothing is cut where the shipped distance ends.
- **Measured, not changed**: the Sahel's soft ruled edge is the palette's khaki-to-forest step
  (finer jitter moved under 1% of pixels); left for a biome-palette round with `audit_biomes`.
- Timing: within noise (8 interleaved repeats at a coastal close-up, 3.45 vs 3.55 ms p50).

## The round before: clouds that read as clouds (3.18, 2026-09-26)

The user, on the live 3.17: "something is now clearly wrong with our plates - there is a white shade
or pattern that appears and moves with our continents, it is unclear if these are supposed to be
clouds or parts of the land." It was 3.17's stratocumulus decks (README 7.65): grown in every gulf,
bay, seaway and shelf sea with land to its east, drawn with a Worley-cell mesh to a coast-set edge.
`index__CFRAG`: a deck now needs deep water (-1.5 to -3.5 km ramp), open ocean to the west (land
share 8-38 degrees west under ~0.1) and a coast upwind, and it thickens the existing weather field with
a sheet from the same noise family (no cells). Verified on the user's five scenes (850, 370, 270, 160
Ma and the Tonian bay), at hemisphere zoom at six ages, and by a mask replica over twelve ages
(decks off California, Peru, the Canaries, Namibia, W Australia today; the western margins of each
era's continents before). The other pale shapes in the screenshots were terrain (a submarine plateau
at 270 Ma, a basin seen through thin cloud at 160 Ma) and the UI panel's backdrop edge.

## The round before: subduction, weather that moves, cards that vary (3.17, 2026-09-26)

The user, on 3.16: "Let's make some more general systematic improvements ... a fluttering effect in
the Tonian ... smoother land movements, natural coastlines ... dynamic land and sea crust movements
... model subduction ... the divide between deep sea floor and shallower crust ... looks a bit fuzzy
... the flora/fauna ... could be diversified - we shouldn't have e.g. the same butterfly species over
and over again ... clouds ... pop in, and they don't move and form new clouds."

- **The Tonian flutter (README 5.14).** The Precambrian's warp and crust frame were PALEOMAP's while
  its terrain is the authored craton poses; both now come from the poses (`build_preframe.py`, then
  `rederive_fields.py --ages 545,...,995`). Crossing jump 16.5 -> 2.1 at 900 Ma. The Precambrian's
  names sit on their cratons (`features.PRE_CRATON_LABELS`).
- **Weather (5.14).** `index__CFRAG`: clouds advected by trades/westerlies/polar easterlies with
  eddies, renewed in cycles, orographic cloud, stratocumulus off cold west coasts; `?wind= ?wcyc=
  ?orog= ?scu=`; no pop at a preview.
- **Sea floor (5.14).** The shelf break is a signed distance in `_w`'s blue (`shelf_edge.py`).
  **Subduction trenches** from a signed distance in `_f`'s alpha (`trench_field.py`): unwarped,
  blended as a distance, trough + inner wall + outer rise + arc behind intra-oceanic zones; lines are
  Merdith's carried into PALEOMAP's frame and snapped to the margin foot. `?trench=0` off.
  `build_foreland.py` writes the alpha too. The Caspian is back at 0 Ma.
- **The frame finding (7.57, 7.58).** `plates_time.json` was Merdith's frame at every past age: the
  arc channel (`build_arc.py`, now on the carried lines), the overlay (`reframe_plates.py`, run after
  `build_plates_gplates.py` every time) and the Precambrian overlay (`pre_boundaries.py`, from the
  craton model) are all fixed. A slot index is not a plate id.
- **The waterline (5.14, 7.63).** `uCoast`: coasts shifted sideways by a coherent few-km fractal in
  the coastal zone. `?coast=0` off.
- **Cards (5.14, 7.61, 7.62).** +378 regional genera (three `taxa_src/*_regional.py` batches; registry
  1,943); one province marker leads per section, rotated by label; near-ties broken by a stable hash.
  Distinct lists 6,173 -> 12,855. Read `audit_biota.py --placements` after any batch: this round's
  reading boxed ~60 genera to their localities (Hațeg, the Gobi, Lufeng, Jehol, the Wealden...).
- **Measured, not changed:** keyframe crossings in the Phanerozoic show no jump (frame-to-frame change
  at a crossing within the interval's own spread at 100, 250, 400 Ma).

## The round before: the future engine, the rain anchor, the herringbone (3.16, 2026-09-26)

The user, on 3.15: "yes, download it and fix the rain anchor. And let's address the remaining still
open items. The future should be improved overall - let's close/narrow the Atlantic, and let's
ensure that we simulate tectonic hypothetical future movements realistically - e.g., right now
Australia at +250 still retains its shape, which seems unrealistic."

- **The future is a plate engine (README 5.1b, 7.48–7.52, 7.56).** `build/future_tectonics.py`
  (plates, kinematics, collision integration, `render`, margins) + `build/future_story.py` (the
  Scotese 2018 storyline as docks). Continents that overlap push each other apart along the
  contact, bounded by convergence, the whole leading edge yielding; convergence thickens crust (E).
  `build_fields.future_grid` reworks strained crust (majority land/sea, E supported at a flexural
  scale), mends tears, ranks the Pacific's floor lowest, raises Andean arcs off the ocean-facing
  coasts of `ACTIVE_MARGINS`. The Atlantic closes (+225–250); Australia crumples (46% strained at
  +250, outline 24% off rigid). States are fingerprinted: edit the story or the integrator and
  `--integrate` again (~6 min) or every step refuses. Rebuild order: `--integrate` →
  `bake_future_p.py` → `rebuild_future.py --workers 12` (~13 min) → `rederive_fields.py --future`
  → `build_plates_future.py` → labels. `build_fields.STAGES = {}` captures the surface after each
  stage for debugging.
- **The rain anchor (README 5.13).** `build/rain_anchor.py`: WorldClim 2.1 in git-ignored
  `data/worldclim` (licence forbids redistribution; only the model-derived calibrated field ships),
  quantile-mapped, log-ratio correction at ~80 km, carried by the slot rasters, faded out by 35 Myr.
  Spearman 0.644 → 0.988 over 67 sites; `audit_biomes` fails if the anchored field ranks worse.
- **The herringbone (README 5.13, 7.55).** Sub-grid erosion octaves: two wavelengths per pivot
  cell (`?eroC=`), lit at 0.55 per octave (`?eroG=`), steered at 1.0 (`?eroW=`), jitter 0.35
  (`?eroJ=`) with regional spacing.
- **Labels.** New: Trans-Antarctic Ocean, Verkhoyansk Ocean, Atlantic Sea, New England and
  Brazilian volcanic arcs, North Antarctic Range; gone: East African Ocean, Somalia, Afar Seaway.

## The round before: close zoom, colour, lakes and the future's names (3.15, 2026-09-26)

The user, on 3.14: "fix the blurry close zoom and the colours issues. And let's address the future
era issues and fix the future labels".

- **Close zoom (README 5.12, 7.43, 7.46).** `?show=15` at zoom 1.35 showed 5–50 km clouds of light
  and shade over plains and mountains alike, from four terms that were not slopes: the detail
  differenced 47 km apart, random-tilt grain at 44/16/6 km, shadowed faces clamped to one floor,
  and sub-grid relief a fifth of real. Now: the detail's own slope over ~a pixel as the footprint
  shrinks (`gNearW`; `?near=` `?nearK=`), the coarse grain stands down (`?ngC=` `?ngF=`), shadowed
  land keeps 0.3 of the cosine against the smooth flank (`?shF=`, `nrmS`), the erosion relief's
  sub-grid octaves start 1.5× and keep 0.78 (`?eroB=` `?eroR=`). Frame cost unchanged at the old
  anti-alias ramp; `?eroFa=1.8&eroFb=3.6` draws the 3 km octave for +3.5 ms (not shipped).
- **Colour (README 5.12, 7.44).** The prairie's rectangles were AVIF block edges read by `rug`
  under a 350 m aridity-lowered treeline: decisions read `rugC` (1.5 codes), and the band a drought
  lowered needs a range. Arid basin floors are pale (`?floor=`). BC's brown ranges, the orange
  Ganges and Tibet's snow are the present-day rain field (README 9) and are NOT fixed.
- **Lakes (README 5.5).** Overflow breaches by discharge (`BREACH_Q`), deep floors scale with the
  catchment's humidity (`HUM_DEEP`), the record's lake labels keep their basins (`record_points`,
  reads `web/labels.json`, so labels before lakes), shores against the σ-1 surface.
- **The future's names (README 5.1b).** `build_webdata.future_label_pass` + `features.FUTURE_LABELS`
  place every future name on the future terrain and window it to where it validates. Amasia and the
  Pan-Asian Rift removed; Trans-Atlantic Belt dropped by the pass; cards say where this drawing
  differs from Scotese 2018 and Farnsworth et al. (2023, not 2024). Two latent bugs it exposed:
  `biota.label_point` read `tr[0]` as today (7.45), and the label-window audit read "survives to
  the present" as "ends at 0 Ma".
- **Three render audits had read August screenshots for seven weeks (7.47).** Re-shot, the Permian
  desert check failed on a frame that sat on the temperate belt; the model's desert heart reads 0.01
  green. `build_site` now re-takes stale shots before those audits run.

## The round before: mountains, third pass (3.14, 2026-09-25)

The user, on 3.13, with three Google Earth views (BC Coast Mountains and the Rockies, the Basin and
Range, the Himalaya and Tibet): "add thrust-sheet structure so the ranges look more linear, and
let's fix the belt lakes. Overall the mountains are improved but still need work."

- **Belt lakes were three things (README 7.38, 7.39; MODEL-GAPS third pass).** The relief's hollows
  (its check now reads the lake bake's exact view, fills against the ocean, raises to the spill);
  the AVIF codec (pits of 30–150 m read as basins: `bake_lakes.drop_unresolved` keeps a basin only
  if it is one 8-bit code deep); and a nondeterministic sea floor (`seamounts.py` seeded chains
  with the salted `hash()`, so every pool worker drew different seamounts and no A/B repeated).
  Belt lake bodies 300/400/700 Ma: 13/24/15 → 0/3/1.
- **Thrust sheets** on a strike potential (`relief.strike_potential`, `_sheet_family`): three
  families (45/140/300 km apart), each sheet a lens with its own strength along strike, gated
  per family (`family_gate`). The first version drew fingerprint whorls: u/λ(x) with u in the
  thousands of km (7.31), and a material coordinate blended between plates' frames (7.40, now
  `relief.Material`: noise per plate, blended by value).
- **The range scale is structure (7.42).** The landscape model drains across strike whatever its
  forcing; the 2–4 px band now mixes the major ranges in, and a fourth band (σ 4–8 px) is laid from
  the sub-belts, calibrated to real belts (`STRUCT_BANDS`, `REAL_Q3`). Control coherence
  (1–2/2–4/4–8 px) 0.36/0.32/0.36 → 0.43/0.44/0.51, real 0.38/0.44/0.53.
- **Shader**: land hillshade by scale (`?hsC=` `?hsF=`), the erosion relief steered by the fine
  gradient (`?eroS=`), `rug` as relief not slope (7.41: its zeros on every crest drew the orange
  and pale-green squiggles), laterite only on low ground, ergs only in basins below ~1.5–2.6 km.
- Test harness for this kind of work: a symlink farm of `web/fields` in the scratchpad with test
  bakes in it, served as `web/fields_test` (`&fieldbase=fields_test/`). **Remove the symlink
  before committing.**

## The round before: mountains, second pass (3.13, 2026-09-25)

The user, on 3.12: "the mountains still have pop in and look symmetrical. the future mountains look
too clumpy still and seem not to account for erosion. Let's keep making changes until these
resemble real world mountains a la google earth."

- **Pop-in = a coordinate frame (README 7.33).** `platerot.json` axes are z-up; the shader is y-up
  with latitude mirrored; unmapped, so every crust-keyed texture jumped at every keyframe, app-wide,
  since H2. Mapped (x,y,z)→(x,−z,y) in `app.js` (three sites), plus `gMatOff` (rotate where the crust
  sat at keyframe A). `?show=16` draws the material coordinate; `?matoff=0` the old offset.
- **Symmetric/clumpy = the per-pixel relief's limits.** The relief now goes into `_e`: `relief.py`
  (wedge toward the foreland → `lem.py`/`lem.c` steady-state stream power under the keyframe's
  rainfall → three bands matched in amplitude and distribution to real belts by height and slope),
  for every upland older than 55–70 Ma and the future's smooth belts. Hooked into
  `build_fields.export` and `reskin_seafloor.save_eo`. The deficit then reads 0 in baked belts, so
  the shader's coarse octaves stand down and only 12 km and finer are drawn per pixel.
- **The calibration method is a control (7.35)**: blur today's belts to an envelope, re-grow, compare
  beside the real ones in the app. Rock bands parallel to the belt (`strike_bands`, keyed to the
  envelope's contours) are in; noise stripes failed (worms). Remaining shortfall, measured:
  elongation along strike (coherence ~0.28–0.31 against real 0.44–0.53).
- **Ice sheets low-pass their bed** in the shader (keep the ±137 km regional slope, drop the bed's
  relief inside a sheet): with relief in the field the 700 Ma snowball drew ridges through its ice.
- **Lakes**: the lake bake reads `_e` at half resolution on the 8-bit encoding, and averaging dammed
  the new valleys' outlets (7.37); `relief.fill_new_pits_coarse` fills new hollows as the lake bake
  sees them, so belt lakes are no more than the source's own.
- The bake: `build/bake_relief.py` (12 workers, ~25 min for 240 keyframes; `reskin_seafloor.py`
  is the serial equivalent), then `build/rederive_fields.py` (`_t _q _x _d _w _f`, the present-day
  lakes, the manifest, with a census), then both sheet sets and the preview.

## The round before: mountains (3.12, 2026-09-24)

The user: "our mountains before the end-Permian and in the future still look not good -- the
pre-end-Permian mountains look like symmetric triangular prisms, and the future mountains clump
up unrealistically... Let's fix these mountains so they look and appear natural and complex."
(The future in general being rough was deferred by the user: "we'll address that later".)

**What was wrong, measured.** Inside belts, the relief finer than ~60–90 km is 84 m at 1 km and
176 m at 2.2 km of regional elevation today, 16–44 m at 300–400 Ma, 11 m in the Precambrian,
~23 m on the future's belts: Scotese drew old belts as smooth envelopes and the future's belts
were gaussian domes over the plate-overlap patches. The prism's dark face is shade clamped at
zero (a smooth flank at the base's ~156x is tilted past the sun), not colour (README 7.30).

**What shipped.**
- `build/relief_deficit.py` — the relief deficit in the blue of every `_f` (`build_foreland`
  writes it too). `--stats`, `--calib`, `-j 4`.
- `eroRelief()` in `web/shaders/index__FRAG.frag.glsl` — a slope-steered, branching erosion
  filter, material-keyed, 96 km → 0.75 km; coarse octaves times the deficit, fine ones always;
  analytic slope into the normal; height into z and tone; the envelope's face handed to the
  facets; faded under ice; no new water. The fold-axis noise compression (fingerprint whorls,
  7.31) is retired while it is on. Knobs `?ero= ?eroN= ?eroF=`, masks `?show=10..15`.
- `_zone_orogen()` in `build/build_fields.py` — the future's collision zones as plateau + a main
  range on the pruned medial axis (7.32) + swell + crust-keyed segmentation; 50 future keyframes
  rebuilt with their `_d _w _f _q _x`. +250 Myr: >2 km 13.0, >4 km 2.5 Mkm², summit 6.5 km.
- Both sheet sets re-baked, the preview atlas rebuilt; `FIELD_V`, `SHEET_V`, `IMAGERY_V` bumped.

**Open, none of it asked for.** The Precambrian belts are 1–1.5 km swells and are dissected
lightly (little relief to cut; their height is `precambrian.py`'s). The future ranges sit where
the rigid groups overlap — the same kinematic input as before, drawn as an orogen. The future
still carries the Antarctic ice surface as land. **The future's orogen LABELS are fixed authored
points** (`features.py`: Neo-Himalaya 60°E 25°N, Trans-Atlantic Belt 0°E 25°N, Afro-European Belt,
Australasian Belt) with no tie to where the model's collision zones are: at +250 Myr the
Neo-Himalaya label sits just east of the new range system and the Trans-Atlantic Belt over the
sea, and that label's text describes an Atlantic closure this model's +250 frame does not show.
Pre-existing (labels.json did not change this round); it belongs to the deferred future round —
position them from `_zone_orogen`'s medial axes, or re-word them. Judge the look on a real display: `?ero=0`
beside the default, and `?eroN=` (normal gain, default 100) / `?ero=` (depth) to bracket it.

## The flora-and-fauna task (3.6–3.11)

The user asked for the feature cards' flora and fauna to be fixed **systematically**: every card
rich, accurate, diverse, with the right icon, the right organisms for that place and time, and a
tracking system so it cannot decay. The system shipped in 3.6; 3.7–3.11 (2026-09-22) added
depth — 409 taxa for the seas, Palaeozoic land and the Precambrian — read the placement
listing at thirty-four ages and re-read it after every batch, re-anchored nine mislaid
labels, hand-drew the last forms, closed the five 404s, rewrote the class-level curated
lists by tool, and split every region code that was two crusts (East Asia into four blocks,
Australia into two, Europe into two, eastern North America into two). The user's
instructions were "keep going until completion", then "the remaining placement ages and the
Mesozoic seas", then "the late Palaeozoic shelves and the in-between ages, Precambrian,
region codes", then "the eu split and the early Palaeozoic seas, and Ediacaran, and the
re-read", then "address all remaining next round/handoff items": all done; the queue below
is what depth remains, and none of it was asked for. There is no open loop; every round ends
deployed and verified live.

## How the system works, in one paragraph

Every organism is declared once in `build/taxa/*.json` (form → drawing; `fad`/`lad`; `range` in
present-day crust codes with time slices; `hab`, `lat`, `box`, `avoid`). `biota.compose()` builds
each label's card per whole-Myr age: curated list (`life_data.json`, authority over place, none
over time) → province markers → registry fill, filtered by lifetime, crust, habitat, latitude and
the taxon's own range within the region, balanced into Fauna / Flora / other. Label-side setting
is dated: `SUBMERGED`, time-sliced `LABEL_HOME`, `HABITAT_SINCE`, the polar rule. It ships as
`cards` in `web/life.json`. `audit_biota.py` replays all 38,036 card-ages from the shipped file.

## The measurement harness — reuse it

```bash
cd build
../venv/bin/python biota.py --check                    # registry: schema, form, range vs PBDB
../venv/bin/python biota.py --card "Lake Titicaca" 0 3 # compose one label, no rebuild
../venv/bin/python -c "import build_webdata as b; b.build_life()"   # rebuild web/life.json (~2 min)
../venv/bin/python audit_biota.py -v                   # the gate, with detail
../venv/bin/python audit_all.py --quick                # everything against baselines
../venv/bin/python verify_cards.py tag "Alps@0" "Antarctica@20"     # -> build/verify/cards_tag.png
../venv/bin/python verify_icons.py forms               # icon contact sheet
../venv/bin/python pbdb.py --top sa-s 23 5.3 Mammalia 40            # what the PBDB has for a region x interval
```

**The review that finds misplacements** is a listing, not a rule: for the present day, print
"taxon → labels it lands on" for every non-curated taxon and read it. The tool is
`audit_biota.py --placements <age>` (taxon → labels, curated entries left out).
Every defect of the second half of this round
was found that way. Do the same for 1–5 Ma, 50 Ma and 150 Ma next.

New organisms: add `E(...)` lines to a batch in `build/taxa_src/`, run it, then
`taxa_src/fetch_evidence.py <file>` (PBDB cross-check; resolve findings in the batch SOURCE, never
the JSON), then ALWAYS re-run `taxa_src/ranges_within_regions.py`, then `build_silhouettes.py
registry` for own drawings, then `fix_form_icons.py` if a form pass ran.

## State right now

- 3.22 (fjords and rias) is on a branch until the user merges it; the merge is the deploy.
- Last live deploy: **`DATA_V=20261110-0154`**, release 3.21 (lakes in the colour of their era's
  sea, scaled by size; shader and both sheet sets only, fields unchanged; `SHEET_V`/`IMAGERY_V`
  `'20261110a'`, `FIELD_V` still `'20261109-320'`). Before it:
  **`DATA_V=20261110-0033`**, release 3.20 (the waterline as a baked distance,
  shallow water and lakes by kind, the strand and the tidal fringe), commit `9177105e` (the record
  is the commit after it), verified live (the page carries `shoreZ`, `uShore` and the river cut-off,
  `FIELD_V='20261109-320'`, `SHEET_V`/`IMAGERY_V='20261109a'`; the served `phan_0000_w.webp` and
  `sheets/phan_0000_s.avif` are byte-identical to the local ones, the first with the coast distance
  in G, the second 4096 wide; `sheets2048` is 2048 wide; 5 Ma keeps its 11,348 dry texels; the
  update log leads with 3.20). Not checked live: a rendered frame in a real browser (the local
  harness rendered the same files). Before it:
  **`DATA_V=20260927-0025`**, release 3.19 (the sea's rainfall filled from the
  land, clouds that form and dissipate, the observed decks, trenches that bow), commit `a336359b`
  (the record is the commit after it), verified live (the page carries the new shaders and
  `FIELD_V='20260926-319'`, `SHEET_V`/`IMAGERY_V='20260926d'`; the filled `phan_0000_r.webp`
  served; the update log leads with 3.19; no console errors; the US east coast green to the
  shore). Before it: 3.18, `DATA_V=20260926-2210`, `b07d3e2c` (the
  stratocumulus decks only where they form); 3.17, `DATA_V=20260926-2144`, `c4c35dc3` (subduction
  trenches, the overlay in the terrain's frame, the Precambrian's own motion, moving weather, the
  crisp shelf break, the waterline, +378 regional taxa). Before that:
  3.16, `DATA_V=20260926-1126`, `c9b93685`; 3.15, `DATA_V=20260926-0618`, `0715ef78`; 3.14, `DATA_V=20260926-0235`, `977ca9e8`; 3.13,
  `DATA_V=20260925-1925`, `8119fd30`; 3.12, `DATA_V=20260925-0752`, `08d2f435`.
- The render audits' shots are re-taken by `build_site` when stale (`build_site_shots.py`,
  README 7.47): ~1 min of GPU per build. The deep-time Permian frame moved to the model's own
  desert heart (7.6E 23.4S); the old 2E 45S frame sat on the temperate belt.
- Cache versions: `FIELD_V='20261109-320'`, `SHEET_V='20261110a'`, `IMAGERY_V='20261110a'`
  (in `web/app.js` AND `web/ambient.html`). Backups of the 3.19 `_w` fields and both sheet sets
  were kept in the session scratchpad only.
- Nothing uncommitted that matters; `build/verify/` (proof PNGs) and `data/pbdb/` (the PBDB
  cache) are gitignored on purpose.
- `audit_all.py --quick`: all validators at baseline (label windows 2: Gondwana, Kazakhstania, the
  known pair; the audit now treats a block alive today as alive in the future). Biota: 14 hard checks at 0; parent-form
  drawings **0** (ratchet at 0); curated exceptions **12**. The frame gate is skipped under `--quick`.
- Registry: **1,565 taxa** in 26 files; 744 illustrations shipped. ~560 taxa carry a box,
  avoid list, sliced latitude, dated habitat or block-level range. The curated record
  (`life_data.json`, 212 spans) is genus-level wherever the registry can be: 63 class-level
  names replaced by `taxa_src/upgrade_curated.py`; class-level curated slot-ages 6,188 → 2,840.
- Marine slot-ages at class/order level, by `build/measure_generic.py` (run it on two
  `life.json` files side by side; the 3.7–3.8 figures used an unrecorded counting and are not
  comparable): Cz 20%, Mz 25%, late Pz 25%, early Pz 22%, Pc 38%.
- Placement listing read at: 0, 3, 5, 10, 15, 20, 35, 40, 50, 60, 80, 90, 100, 110, 120, 150,
  170, 190, 200, 215, 230, 250, 265, 280, 300, 320, 350, 375, 400, 420, 450, 480, 500, 600 Ma.
- Region codes: `as-ne as-s as-ic as-sb` (East Asia by block), `au-w au-e`, `eu-n eu-s`
  (Baltica–Avalonia / the peri-Gondwanan south), `na-e na-av` (Laurentian craton / the
  Avalon and Carolina terranes); `as-e`, `as-se`, `au`, `eu` are aliases and `na` includes
  `na-av` while `laurentia` does not. `pbdb.REGIONS` is first-match boxes;
  `biota.LAND_CODES`/`ALIASES`; after any change run `taxa_src/recode_regions.py` so the
  PBDB evidence on every entry is binned under the new table (offline, from the cache).

## What the sixth round found (3.11)

1. **The curated record was the last class-level layer**, and it is fixable by tool: a curated
   name has authority over place, so the upgrader applies the composer's own place rules
   (at_home, in_reach, latitude, habitat, at three ages the genus is alive) before it lets a
   genus in, and keeps the curated prose on the first genus because the prose is about the
   place. 49 names stay: the Tonian oceans' acritarchs and cyanobacteria (the honest answer),
   vent Archaea, the Arctic's cold bivalves (a KEEP list with reasons).
2. **A two-realm genus must be written in the realm the span asked for**: Groenlandaspis is
   `fresh` first and `sea` too; written as `fresh` on the Kaskaskia Sea it tripped the
   realm-lock validator. The upgrader writes the curated realm.
3. **A group is matched by classification tokens AND form**, and forms lie: an edrioasteroid
   drawn as a crinoid matched "Crinoidea"; an anaspid drawn as an ostracoderm matched
   "Osteostraci"; a tommotiid's PBDB phylum is Brachiopoda. `GROUPS` names the tokens and
   `EXCLUDE_FORMS` the exceptions; read the report before `--apply`.
4. The Cryogenian record is thin but not empty (Bavlinella, Leiosphaeridia, the Datangpo and
   Twitya beds); the stage-marker agnostoids are cosmopolitan by nature, so the early
   Palaeozoic's generic share does not fall further from them.
5. A proof sheet composes a card for a label at an age the label does not exist (Avalonia at
   515 Ma): the composer answers, the shipped data has no run, the sheet shows an empty card.
   Choose ages inside the label's span.

## What the fifth round found (3.10)

1. **A code split is three edits and one script**: boxes in `pbdb.REGIONS` (the new leaves
   first, first-match), leaves in `biota.LAND_CODES`, the old code in `biota.ALIASES` (and
   in the group aliases it belonged to), the palaeo-frame `LABEL_HOME`s that named it, then
   `taxa_src/recode_regions.py` so the evidence speaks the new codes and `biota.py --check`
   can dispute a range. Narrow entries by evidence (≥5 collections in one leaf, ≤2 in the
   other, only for ages when the leaves were separate crusts) plus the one-locality names.
2. **`PATCH` is a dict literal and Python keeps the last of a repeated key** (README §7.29):
   51 names had silently lost an earlier round's field. `_patch_merged()` merges by `ast`.
3. Within a leaf there is still structure: Avalonia vs Baltica inside `eu-n`, Mongolia vs
   North China inside `as-ne`, Carolina vs Avalon inside `na-av`. `avoid` and boxes carry
   those; a further split is only worth it when the listing shows a card wrong because of it.
4. The Tonian craton cards had no named assemblage for West Africa, the Congo or the
   Kalahari; the record has them (Atar, Mbuji-Mayi, Rasthof). An assemblage ranks behind
   real genera on a card by design, so the cosmopolitan Tonian genera show first.
5. Sponges were dated to the Tonian by a molecular-clock note; the card at 1000 Ma said
   Porifera. The fad is now the Cryogenian biomarker (660 Ma).

## What the fourth round found (3.9)

1. The in-between ages found the same shapes as before at a finer grain: a Pliocene Arctic
   card typed "tundra" from 5 Ma took hipparions and chalicotheres at 71°N (the label now
   begins at 2.8 Ma with the ice; latitude bands on the genera); families with one continent
   per epoch (anthracotheres, entelodonts, brontotheres, carcharodontosaurs) ranged by time
   slice; genera of one formation (Chinle, Germanic Keuper, Karoo, Cowie Harbour) given boxes.
2. **A box is not consulted on an ocean card** — an ocean has no footprint — so a coastal
   species with a land code reaches every basin that code touches (Thalassocnus on the Atlantic
   and Southern Ocean). Give a shore animal its basin code only.
3. **A label on the right crust today can ride the wrong plate.** The Tethyan Himalaya at
   (88, 29) sat on the Lhasa polygon 30 km north of the suture; at 110 Ma its card stood at
   12°N with India at 43°S. Moved to Tingri (87, 28.5), plate 501; a third detector in
   `audit_label_plate.py` compares each label's home-code continent with its plate block
   (README §7.27). The Anatolide-Tauride block is ACCEPTED there with a reason.
4. **A block resolved by nearest anchor drifts with the age.** "Amuria" is not the province
   model's "Amuria / Mongolia", so the fallback gave it North China's block and a Cathaysian
   banner over an Angaran list. `provinces.LABEL_BLOCK` (README §7.28).
5. Mongolia shares `as-ne` with North China but was Angaran in the Permian: `_NOT_CATHAYSIA`
   avoid lists on the Cathaysian flora until the code is split further. Likewise `eu` spans
   Baltica and the peri-Gondwanan terranes (`_PERI_GONDWANA`).
6. The generic-share measure was quoted from an unrecorded script; now `measure_generic.py`.

## What the third round found (3.8)

1. The later placement ages found fewer, and different, things: lineages shown before they
   reached a continent (ceratopsids in Asia, hadrosaurs in the south), an animal of one
   Lagerstätte on every label of its continent (Scelidosaurus, the Jehol fauna), provincial
   floras leaking across `as-e`/`as-se`/`eu` (Angara, Cathaysia), and a warm Laurentian shelf
   fauna reaching the cold Gondwanan margin through the ocean codes. `avoid` and latitude
   bands did most of the work; boxes need present-day points that palaeo labels lack.
2. A region code can be two provinces at once (`as-e` = North and South China; `as-se` =
   Indochina and Sibumasu). `avoid` by label name is the honest tool where no box can separate them.
3. An oceanic terrane (Wrangellia) typed "island" was a land card with dicynodonts. SUBMERGED
   with a reef/shelf habitat is the setting for an arc.
4. The PBDB's "sea" pseudo-region (collections on no continent) counted against every authored
   range; a basin code now answers it.

## What the second round found (3.7)

1. **Depth changed the composer's job.** With genera available, curated class-level names
   ("Brachiopoda", "Ichthyosauria") were still filling the cards; they now keep one slot when
   four genera are at hand. Genericness on Palaeozoic sea cards nearly halved.
2. **The placement listing at deep time finds a different class of error**: a lineage shown
   before it reached a continent (Rhododendron on Eocene India, Nothofagus on Miocene Parana),
   a cosmopolitan Palaeozoic plant that was really provincial (Lepidodendron, Cordaites,
   Calamites on Gondwana; Rufloria in China), a Solnhofen animal on every Jurassic European
   label. Boxes and time-sliced ranges fixed them; the polar rule needed the LPIA.
3. **Six labels rode the wrong continent** because a palaeo coordinate happened to be land
   today (README §7.24). The home-crust detector in `audit_label_plate.py` catches this class.
4. **Overlapping curated spans lost taxa silently**; **a province name shared across schemes
   swapped descriptions** (§7.25); **a batch writer regenerating its file discarded what tools
   attached** (§7.26). All three fixed structurally.

## What the first round found (3.6)

1. The three reported defects had one shape: **a value with no declared lifetime, place or form
   cannot be wrong in any way a script can see**, and a fallback that always succeeds hides the
   rest. Icons were bound by name substring with a per-realm fallback; province markers were bare
   tuples. (README §7.18.)
2. Region codes are continent-sized. After the registry shipped, the present-day listing still
   showed alligators on the Great Lakes and Amazon dolphins in Titicaca. Fixed with `box` +
   label footprint + `avoid` + altitude-aware habitat (§7.20).
3. "Cosmopolitan" was three false claims: mid-ocean crust, post-Eocene Antarctica, polar ground
   (§7.19).
4. Sixteen labels typed as land are drawn under deep water. The present-day DEM check found them
   mechanically; `SUBMERGED` carries the dates for the past.
5. The province model called every warm sea after 14 Ma "Indo-Pacific". Split by basin hint.
6. Registry notes leak place ("of the interior sea", "here"). Notes are now place-neutral by
   contract and local notes apply only where the taxon is curated (`run[6]`).

## Traps that have each cost real time

- **Subagents for bulk authoring exhausted the account's session limit twice** (12 Fable agents,
  then ~20 Sonnet agents; Sonnet also hit the 64k output cap on sheets over ~50 taxa). Writing
  compact `E(...)` batches directly was far cheaper and better. If agents are used at all: ≤25
  items per sheet, an explicit output budget, patches only.
- PBDB and PhyloPic homonyms (§7.21). Match classification, not just the name.
- The batch scripts regenerate their own JSON: re-run `ranges_within_regions.py` after any of them,
  and put every authored edit in the batch source (the writer preserves only tool-attached keys).
- `build_site.py` refuses when the timeline changed and the preview atlas was not rebuilt: run
  `build_timeline_preview.py` and bump `IMAGERY_V` in BOTH `web/app.js` and `web/ambient.html`.
- Headless Chrome: no spaces in `file://` paths; `--headless=new` never exits after a
  screenshot — wait for the file and kill the PID (§7.23).
- Git on this repo is slow; a timed-out `git add` leaves `.git/index.lock`.
- `build_webdata.build_updatelog()` must run before `build_site.py`, or `docs/updatelog.json`
  ships the previous release's log.
- Add a release to `build/updatelog.json` (the source), never to `web/updatelog.json` (generated):
  3.17 and 3.18 were written into the generated copy only, and the next `build_updatelog()` would
  have dropped both (found and ported in 3.19).
- The live stamp is in the PAGE (`?cb=`), not in `app.js`: a poll that greps the wrong URL
  reads an empty string forever and looks like a deploy that never landed.
- A name written twice in `ranges_within_regions.PATCH` is merged now; before 3.10 the later
  entry silently replaced the earlier one (README §7.29). Batch-regenerated files (`x-*.json`)
  are the ones that lose the field; hand-authored files keep what an earlier run applied.
- After a `features.py` change run `build_labels()` as well as `build_life()`; `labels.json`
  carries the tracks the cards' palaeolatitudes come from.

- **Mountains (3.12).** Split albedo from lighting (`?show=14/15`) before tuning either: the
  prism's dark face was shade clamped at zero (README 7.30). Measure km per pixel off the camera
  (zoom 2.5 is ~7 km/px) before choosing octave scales. The sheet bake used to stall for its whole
  deadline on the 1000 Ma keyframe, whose `_v` the timeline declares absent (fixed in
  `_sheetKindsResident`). `bake_sheets.py` always writes `web/sheets/` and resets its manifest on a
  width change: park the other set before baking. A driver that uses `multiprocessing` needs an
  `if __name__ == "__main__":` guard: macOS spawns workers by re-importing the script, so an
  unguarded one re-ran every step in each worker (four processes writing the same files) and the
  pool respawned the dying workers until killed by PID.

- **Mountains (3.14).** Test determinism with two different `PYTHONHASHSEED`s, not a repeat in one
  process (7.38). Before trusting an A/B of anything the lake bake reads, compare the exact 8-bit
  field with the AVIF decode: the codec alone doubled belt lakes once (7.39). A per-plate
  `Material` costs ~2 GB a worker; the bake peaks near 55 GB on 12 workers (no swap on 103 GB).
  `?show=6` (rug), `?show=1` (ergs) and `?show=14` (albedo) found the crest squiggles in minutes.

Plus the standing ones: a process backgrounded with `&` inside a tool call dies with the call;
`pgrep -f` matches the waiter itself — wait on a PID.

## The work queue, ranked by how much of the remaining gap each closes

1. **After any batch**: `--placements` at a few ages near its span, read; then
   `taxa_src/upgrade_curated.py` (report, read, `--apply`) so the curated cards take the new
   genera too. These two are the maintenance loop; nothing else in the queue is owed.
2. **What is still class-level is honestly so**: the Tonian and Cryogenian oceans' plankton
   (acritarchs, cyanobacteria), the vent Archaea, the small-shelly interval's list. A further
   Ediacaran Doushantuo–Lantian batch (Weng'an embryos, Lantian macroalgae by genus) would
   move the Precambrian a point or two.
3. **Sub-leaf structure stays on `avoid` lists** (Avalonia/Baltica, Mongolia/North China,
   Carolina/Avalon) until the listing shows a card wrong because of it; none did at fifteen
   ages after the mirrored lists.
4. **The future series' foreland fields are illustrative** (baked from synthesised belts). Fine
   as long as README §9 says so.
5. **The future engine's open items** (MODEL-GAPS 3.16 "Open"): a few sheared remnant basins in
   the Asia–Australia belt at +250 (and two round remnant basins at +150); no subduction of its
   own (ocean floor is outranked, not consumed).
6. **Mountains against the Google Earth references**: mid-zoom softness when a stepped-down
   governor draws the 4096 sheets magnified (bicubic taps gained little; the sheet's texel is the
   limit). The Altiplano's flat interior is real (a closed basin of salars).

## Commands to ship

```bash
cd build
../venv/bin/python -c "import build_webdata as b; b.build_labels(); b.build_life(); b.build_updatelog()"
../venv/bin/python audit_all.py --quick
../venv/bin/python check_shader.py && ../venv/bin/python build_site.py   # stamps DATA_V, writes ../docs
# A SHADER change invalidates both sheet sets and the preview atlas (README 5.9, 5.11):
#   mv ../web/sheets ../web/sheets4096 ; ../venv/bin/python bake_sheets.py --width 2048
#   mv ../web/sheets2048 <backup> ; mv ../web/sheets ../web/sheets2048 ; mv ../web/sheets4096 <backup>
#   ../venv/bin/python bake_sheets.py            # the 4096 set, into ../web/sheets
#   ../venv/bin/python build_timeline_preview.py # then bump SHEET_V and IMAGERY_V in app.js AND ambient.html
# A FIELD change (any _e/_f/...) wants FIELD_V bumped in both too, or browsers keep the old textures.
cd .. && git add -A build web docs README.md HANDOFF.md "Deep Research" && git commit && git push origin main
curl -s "https://augustg97.github.io/tectonic-earth/?cb=$RANDOM" | grep -o "DATA_V='[0-9-]*'"
```
