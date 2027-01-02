# Tectonic Earth

An interactive reconstruction of Earth's surface across 1.25 billion years — from the supercontinent **Rodinia** at 1000 Ma, through **Pangaea**, to the projected **Pangaea Proxima** 250 Myr ahead — as a globe and as an equal-area map.

**Live:** https://augustg97.github.io/tectonic-earth/
**Contact:** August Gweon · augustgweon@gmail.com · august@anthropic.com

---

## 1. What this is trying to be

A **model**, not a slideshow. The app ships physical *fields* per keyframe and assembles the world in a GPU shader at render time. Nothing is a pre-rendered picture of an era.

That choice is the whole architecture, and everything below follows from it:

- A coastline **migrates** between keyframes because the elevation field interpolates, instead of one image dissolving into another.
- Relief is shaded **per pixel**, so terrain keeps its bite at any zoom.
- Detail finer than any field the app could ship — abyssal hills a few kilometres across, gullies on a continental slope — is **grown per pixel from the process that makes it**, so zooming reveals structure rather than running out of it.
- Every layer is derived from the same underlying data, so the layers cannot disagree with each other.

### Goals

1. **Scientific veracity first.** Where the published record says something, follow it. Where it does not, model the mechanism and say plainly that it is modelled.
2. **Coherence.** One world, internally consistent. Boundaries agree with motion; climate agrees with geography; biota agree with the interval and the region.
3. **Detail that survives zoom.** The interesting scales are often below the shipped grid. Those must be synthesised from a mechanism, not faked with noise.
4. **Honesty about uncertainty.** Deep time and deep future are interpretive. The UI says so, and the model degrades gracefully rather than inventing confident detail.

---

## 2. Working rules

These are standing constraints on how work is done here, not suggestions.

### 2.1 Always visually verify

An update is not done when the field contains the value. It is done when it has been **rendered and looked at**. Render the frame, read the image, confirm the change is on screen and is correct.

*Why:* this project has twice had work reported as complete based on field statistics while the feature was invisible on screen.

### 2.2 Fix the system, not the instance

When correcting an error, make the change at the level that fixes the whole **class** across the timeline. If a fossil appears on the wrong plateau, the bug is the region-tagging system, not that one card.

*Why:* this is a coherent world. A patched instance leaves the same bug at every other age and place.

### 2.3 Prefer structural, model-based changes over cosmetic ones

When fidelity is short, build or extend a **model** of the thing — a network, a mechanism, a physical process — rather than tuning noise, amplitudes or colours to imitate the look.

*Why:* several rounds of sea-floor work were spent adjusting procedural texture when the real deficits were structural (a colour ramp that collapsed every depth into one tone; a ridge "system" that was a dozen disconnected arcs with distance interpolated between them). Each cosmetic pass produced a "modest improvement" and never closed the gap. The structural ones did.

*How to apply:* ask what the real-world **object or process** is — a connected spreading network segmented by transforms, normal faulting producing tilted blocks, turbidity currents cutting canyons — and model that. Let the appearance fall out of it.

### 2.4 Measure before tuning

Before adjusting an appearance, measure what the field actually contains. Two of the longest-standing sea-floor defects were invisible to inspection and obvious to a histogram:

- the elevation quantum is **105 m at abyssal depth**, and it feeds a normal of `(-gE, gN, 300)` — a **19° tilt per level** on a plain that is genuinely flat;
- half of all adjacent abyssal cells differed by exactly zero. The "texture" down there *was* the quantisation staircase.

### 2.5 Track every request; never silently drop one

Keep a running list of each round's items and address all of them. If something genuinely cannot be done, **say so explicitly and say why** — do not omit it.

### 2.6 Always deploy

Every round ends with `build_site.py` → commit → push to `main`, and a check of the live `DATA_V` stamp. Local-only changes are invisible to review and read as "not done".

---

## 3. Repository layout

```
build/          52 Python modules, ~16k lines — the offline pipeline
web/            the app, split (WP-10 D5): index.html is the markup, style.css
                the styles, loader.js the request broker and the pure time
                policy (Node-testable, build/test_loader.mjs), app.js the
                application (~4.5k lines), and web/shaders/*.glsl the seven
                shaders, which check_shader.py validates and packs into
                shaders.js (generated). build_site.py inlines all of it back
                into one deployed docs/index.html
web/imagery/    the NASA cloud field and the timeline preview atlas, each with
                its provenance/metadata JSON (§5.7, §5.11); shipped to docs/imagery
web/fields/     ~2,960 field textures (12 kinds × 251 keyframes, some kinds
                absent on a few keyframes), plus a second present-day lake field
                without the geologically young lakes. Gitignored: docs/fields
                holds the deployed copy (or an asset host does, §6)
docs/           the built static site; GitHub Pages serves main:/docs
data/           source DEMs, rotation files, catalogues (not in git)
```

Keyframes are every **5 Myr** from 1000 Ma to +250 Myr — 251 of them.

Build scripts use relative paths (`../web`, `../docs`), so the project directory can move. It has: it lives at `~/Tectonic Plate Model` because macOS TCC gates `~/Desktop` and `~/Documents` and blocked the build mid-session. Do not move it back.

---

## 4. The shipped fields

Eleven textures per keyframe (149 MB for the timeline). Elevation is AVIF (§7.13); the rest are WebP. All are decoded and interpolated between the two bracketing keyframes in the shader, the interval ones (`_v`, `_p`) from the younger keyframe of the pair.

| suffix | field | resolution | contents |
|---|---|---|---|
| `_e` | elevation | 4096×2048 | signed-sqrt encoded, so precision concentrates near sea level — the coastline is the one contour that must interpolate cleanly. Matches the 6-arc-minute source DEM, so more pixels would only interpolate |
| `_r` | rainfall | 1536×768 | smooth, so it costs little |
| `_m` | plate motion | 128×64 | R = east, G = north, B = confidence |
| `_w` | lake depth | 2048×1024 (4096×2048 at 0 Ma) | lossless. R baked standing water, sqrt-encoded metres; G the **coast as a signed distance**, codes 1–250 over ±32 km about 126, + on land (`coast_edge.py`, §5.16), with 255 alone marking a desiccated basin and 0 "no field"; B the shelf break as a signed distance (`shelf_edge.py`, §5.14); A the drowned valleys' guide, 255 none, never under 60 (`drown_guide.py`, §5.17) |
| `_d` | surface process | 2048×1024 | drainage, substrate, fetch; A the **rivers** as a line distance with a size, `63*size + distance` at 0.45 km a step, 255 none (`river_field.py`, §5.24) |
| `_o` | ocean structure | 2048×1024 | R = **crustal age**, log-companded over 0–52° of spreading (190 Myr, the oldest surviving ocean crust); G/B = spreading direction from the age gradient, with confidence in its length |
| `_v` | displacement | 1024×512 | how far the crust under each pixel moves to the next keyframe, east/north in degrees of great circle, B = divergence (`build_displacement.py`), fitted to the coasts and ranges of the maps by `drift_fit.py` (3.40, §5.35) |
| `_p` | plate slot | 1024×512 | index into the per-keyframe rotation table in `platerot.json`, giving each pixel a material coordinate so procedural texture rides its plate (`build_platefield.py`) |
| `_t` | tectonic fabric | 512×256 | R shortening, G/B the fold axis as a double angle (`build_tectonic.py`); A the **belt type**, 1 − arc: a magmatic arc (the overriding plate 150–300 km behind a trench with ocean crust going down) against a fold-and-thrust belt (`build_arc.py`, §5.10) |
| `_f` | foreland flexure | 1024×512 | R the moat in front of a mountain belt (0–620 m), G the forebulge beyond it (0–90 m) (`build_foreland.py`); B the **relief deficit**, 0–1: how much of the ridge-and-valley relief a real belt of that height carries the source never drew there, which the shader's erosion relief fills (`relief_deficit.py`, §5.10) |
| `_x` | drainage coordinates | 512×256 | two potentials fitted to the downhill direction of the PaleoDEM smoothed to ~120 km, χ across the regional flow and ω along it (increasing upstream), one unit per 256 km, gated on plains with a regional slope of 0.2–1 m/km; the tilted plains patches of the atlas are sampled at (χ, ω) (`build_drainphase.py`, §5.10) |
| `_q` | fold coordinates | 512×256 | two potentials fitted to the strike field, φ across strike and ψ along it, one unit per 256 km, 16-bit byte pairs in a lossless WebP; the orogen atlas is sampled at (φ, ψ) (`build_foldphase.py`, §5.10) |
| `_b` | what the crust remembers | 512×256 | R how strong old folding still is, G/B its axis as a double angle, A flat-lying layered rock; each cell carried back on its plate through every older keyframe (`belt_memory.py`, §5.39) |

Temperature is **not** shipped: it is a closed form of latitude, elevation and the era anomaly, so the shader recomputes it for free.

---

## 5. Subsystems

### 5.1 Plate motion and boundaries

Two independent routes, used where each is sound.

**Deep time** (`build_plates_gplates.py`, `plates_time.py`) — the **Merdith et al. (2021)** full-plate rotation model, resolved with pyGPlates into continuously-closing plate topologies per 5-Myr age, with boundaries classified as ridge / trench / transform. Stored in `web/plates_time.json` as `{"c": "ridge"|"trench"|"transform", "p": [[lon,lat],…]}`.

**Two rotation models are in use, and that is deliberate.** Boundaries need resolved topologies, which only Merdith provides. *Feature tracks* — labels, craters, LIPs, the epeiric seas and the hotspot chains — instead ride **Scotese's PALEOMAP rotations** (`paleo_tracks.py`), because that is the frame the PaleoDEM terrain is drawn in, and tracking in anyone else's places a name on one Earth and draws it on another. Until July 2026 the tracks were Merdith's and the gap was patched with a rigid global longitude shift per age (`frame_offset.py`, now deleted — with one frame there is nothing left to correct and applying it would inject the error it used to remove).

Four independent measurements of that switch:

| | before | after |
|---|---|---|
| land-today points landing on abyssal plain (53 points × 10 ages) | 20% | **5%** |
| labels disagreeing with the terrain under them, ≥⅓ of their span | 62 | **41** |
| labels moving more than 15° in one 5 Myr step — impossible for crust | 12 | **6** |
| per-feature medium score, mean over the 124 features the build tracks | 0.819 | **0.971** |

The last is the one that matters, because an average can hide a tail. `Deep Research/modeling/regression_gate.py` scores **every** tracked feature on **its own** age window under both frames and reports the individual outcome: 54 improved, 67 unchanged, 3 down by ≤0.08, **none** a true regression. That harness is the general instrument, not a one-off — §7.10.

Boundaries are derived by **segmenting the surface into plates first and taking the edges afterwards**. An earlier version thresholded a strain field and thinned it, which can only ever give fragments — a threshold crossing is a patch, and thinning a patch gives a broken crest. Real boundaries are not features in their own right; they are the edges between plates, so they are continuous and closed by construction.

**Measured motion** (`motion.py`) — two elevation keyframes are the same crust some millions of years apart, so block-matching one against the next recovers how far each patch of surface travelled. Matching uses a ±15 Myr half-baseline — a 30 Myr window — because over a single 5 Myr step a plate moves well under one grid cell, which integer block-matching cannot resolve at all.

Where there is no structure to match — bare abyssal plain — **no motion is claimed** rather than invented. This matters downstream: an early attempt to find ridges by thresholding this field's divergence marked scattered noise as ridges, precisely because the field is silent by design over the open ocean.

### 5.1b The future series

**3.16: a plate engine, not a warp.** Until 3.15 the future was the present DEM carried on rigid rotations of five plate groups toward authored targets (`GROUP_TARGET`, relaxed apart by `_packed_targets`), with collision zones drawn as synthetic domes where two groups overlapped. Nothing in it could bend: Australia arrived at +250 Myr in exactly today's outline, and the Atlantic never closed because closing it would have laid the Americas on Africa. `build/future_tectonics.py` replaces it.

- **Eleven plates** from PB2002 (Bird 2003): Africa (with Somalia -- the East African Rift fails, Scotese 2018), Arabia, Eurasia (with the Sunda, Amur, Okhotsk and Philippine Sea blocks), India, Australia (with Zealandia), East and West Antarctica, North and South America (each with its ocean-side microplates), the Pacific, and Baja California carved off the Pacific's continental cells. The Pacific carries no continent. West Antarctica is the Antarctic plate's continent on the Pacific side of the Transantarctic Mountains' front (`TAM_FRONT`, Cape Adare to the Filchner) plus the plate's ocean floor nearer to it than to East Antarctica (a Voronoi split on the sphere); until 3.16 it was a lon/lat box, and a box opens as a box -- the Trans-Antarctic Ocean came out as a band along a parallel and two meridians (§7.51's lesson again).
- **Kinematics.** Each plate's rotation is a C1 Hermite spline in rotation-vector space through keyframe rotations, starting from its NNR-MORVEL56 angular velocity: the first 25 Myr continue today's measured motions. After that `build/future_story.py` authors Scotese's stages (Atlas of Future Plate Tectonic Reconstructions, 2018) as docks -- named present-day points fitted onto their partners by a Wahba solve: Australia's Jayapura and Broome against Taiwan and the Sunda shelf (+60), East Antarctica's Davis and Queen Maud Land against Sumatra (+150), West Antarctica rifting away and returning against south-west Australia (+225), South America's Recife and Mar del Plata round the Cape to Agulhas and Queen Maud Land (+250), North America's St John's and Miami against Guinea and Luanda (+250), Baja to Alaska (+90). Continents move 0-6 cm/yr, peaking near 9 as the Atlantic closes.
- **Deformation.** Every plate carries an inverse map W (the material point at each position of its own frame) and an excess crustal thickness E, on a 0.5° grid, integrated at 1 Myr steps from 0 to 250 (`--integrate`, ~6 min). Where two plates' continents overlap after a step, each yields its share (`ALPHA`, the weaker plate more) by being pushed back down the gradient of its depth inside the other (the contact direction, which always separates them -- the relative velocity does not, §7.48), by no more than the step's own convergence (§7.48), with the push applied to the plate's whole leading edge within `W_DEF` = 700 km -- its marginal seas with its continents (§7.49). The push's convergence thickens the crust (E += (1 - `LOSS`) × -div u), E above 0.95 spreads (collapse), and E decays with τ = 160 Myr. Past `D_MAX` = 1,000 km of shortening a plate stops yielding (underthrusting and escape take the rest).
- **The state is stamped with its storyline.** `fingerprint()` hashes the keyframe rotations, the constants and the integrator's own source; `load_state` refuses a state integrated under a different one (§7.56).

`build_fields.future_grid` then builds each keyframe's surface from `FT.render`, which carries the present DEM on the maps:

1. **Claims.** Continental crust outranks oceanic, and oceanic outranks the Pacific's floor, which goes down at every trench round it (§7.50); within a rank a cell goes to the plate it lies deeper inside, so an unresolved overlap splits along its medial line -- a suture -- instead of interleaving the two terrains ridge by ridge. A cell nothing but a hole or the Pacific's floor claims, enclosed by other plates' crust, is a tear and is mended from its surroundings (§7.50).
2. **Compressed crust is low-passed** before it is sampled, at the pyramid level its compression asks for, so a shortened belt comes out as the mass it now is and not as aliased stripes.
3. **Reworked crust.** Where the map's distortion (log stretch ratio plus log area change, from the deformation gradient's singular values) passes 0.35-1.0, the carried surface keeps its regional height and loses its detail, and whether it is land or sea is the majority's over ~2°: enclosed seas close, sheared-out slivers of continent sink.
4. Antarctica's bed rebounds ~650 m as it leaves the pole; slivers between two colliding plates are welded; inherited relief erodes (S3: the Himalaya under half their height by +125, Scotese), except on the Ring of Fire margins Scotese keeps active; **Andean arcs** rise on the Americas' Atlantic coasts from +25 (Scotese: "Boston, New York City and Washington D.C. are carried skyward by an erupting volcanic mountain chain"), at the Cape from +75 and on East Antarctica's trailing edges from +150 -- measured from the coast in each margin's box that faces the ocean going down beneath it (§7.51); E lifts the crust isostatically (`H_ISO` 5.3 km per unit) under a tanh plateau ceiling near 5.5 km; young rifted margins subside and coasts are worked (S5, S7). The relief bake (§5.10) then grows the belts' own ranges.

What it draws: the Red Sea and the Mediterranean close by +50; India's push stalls; Australia drives into south-east Asia, closes the South China Sea and crumples -- at +250 46% of its crust is strained, 30% heavily, its area shortened from 10.8 to 8.7 Mkm² and its outline 24% different from a rigid rotation of today's; West Antarctica rifts away from +75 (the Trans-Antarctic Ocean) and comes back; East Antarctica goes north and meets Sumatra at +150; the Atlantic narrows from +100 and closes by +225-250 with Newfoundland against Guinea and Florida against Angola; Pangaea Proxima forms round Africa.

The sea floor rides the same maps (`oceanage._future` renders the present age field through `FT.render`), the plate-boundary overlay is drawn from the same ownership and motions (`build_plates_future.py`: ridge, trench or transform by the relative motion across each edge, sutures that no longer move not drawn, plates that move as one named as one, Scotese's subduction zones as trenches off their margins), and the labels ride `FT.advance`. After any change to the storyline or the integrator: `future_tectonics.py --integrate`, then `bake_future_p.py` (the export reads its slots), `rebuild_future.py --workers 12`, `rederive_fields.py --future`, `build_plates_future.py`, the labels.

**The future's names are placed on the future (3.15).** Future labels used to be present-day names carried forward on their plates, and several ended up on the wrong ground or on nothing: an "Amasia" over a world where the Americas never reach Asia, a Pan-Asian Rift nothing draws, the Pangaea Proxima Inland Sea named while it was still open ocean. `build_webdata.future_label_pass` now places every name that reaches into the future against the future terrain itself, keyframe by keyframe (`FUTURE_LABELS` in `features.py` says how): a collision belt at the top quartile of the zone where two groups' main bodies meet (`belt`), a crust point carried on its group (`ride`), the largest landmass and its most arid interior (`landmass`, `interior`, the pole of inaccessibility among ground under 0.2 of rainfall), an ocean held between named coasts (`between`) or a sea only once it is enclosed (`enclosed`). A name is shown only over the longest run of keyframes where its feature exists (a continuing name must hold from +5), and one that never validates is dropped rather than drawn on the wrong thing. In 3.16 the names follow the engine's stages: the East African Ocean, the Somali island and the Afar Seaway are gone (the rift fails); the Trans-Antarctic Ocean, the Verkhoyansk Ocean, the Atlantic Sea (the last of the Atlantic, held between Florida and Angola), the New England and Brazilian volcanic arcs and the North Antarctic Range are new; the Trans-Atlantic Belt names the suture from +220; the inland sea is held between Africa's, India's and East Antarctica's coasts and named only once it is cut off. The cards and phases say what this drawing does and cite Scotese's 2018 atlas and Farnsworth et al. (2023).

### 5.2 Paleogeography

Three eras, three sources (`build_fields.py`):

- **Phanerozoic 0–540 Ma** — Scotese & Wright PALEOMAP PaleoDEMs, 6-arc-minute, straight through.
- **Future 0 → +250 Myr** — the *present* DEM carried by the future plate engine (§5.1b): rigid plates that deform where they collide. At age 0 every map is the identity, so the future series begins as an exact copy of the present frame, inherits its full detail, and leaves no seam.
- **Precambrian 540–1000 Ma** — generated cratons (`precambrian.py`), blended onto the real 540 Ma DEM across the youngest 60 Myr so the handoff is continuous rather than popping.

Precambrian coastlines are **generated, not copied**. An earlier version cut cratons out of the modern DEM with lon/lat bounding boxes, which read as rectangles — jittering the edge of a rectangle still leaves a rectangle. Nothing about a 900 Ma coastline is known well enough to trace, so each craton's radius is modulated by three octaves of 3D noise in the craton's own rotating frame.

`epeiric.py` and, since 3.25, `inland_seas.py` (§5.20) flood the epicontinental seas the 20 km global grid cannot resolve, because otherwise a label describes a sea the map does not show. **The climate solve sees the carved terrain, not the raw DEM** — it did not until July 2026, so every seeded sea changed the coastline without making the air over it any wetter. Feeding it in raises rainfall on land that is still land by 17% at 240 Ma, the deep Pangaean interior by 11%, and the ground within a few cells of the new coast by 13%. Global mean rainfall *falls*, which is not a contradiction: 6% of the grid moved from land, where this model reports rainfall, to sea, where it reports almost none. It carried two — the Trans-Saharan Seaway and the Cannonball Sea — and therefore reached 50–105 Ma and nothing else, which left the interval where the reconstruction is *worst* for shelf sea with no seeded water at all.

**Measured against Deep Time Maps (Blakey), an independent reconstruction, at 240 Ma we drew 1.8% shallow sea against his 8.0%, and 93% of everything he draws as shelf sea was dry land in ours.** That was also the whole of the +5 to +9 pp land *excess* at 150–240 Ma: never extra continent, always missing sea. Two mechanisms close it.

- **Eight named Triassic–Jurassic basins**, each with stratigraphic control and its own transgression curve: the Germanic (Muschelkalk), Zechstein, Sverdrup, West Siberian, Sundance, Russian Platform, Neuquén and the Alpine Tethyan platforms. An Arabian carbonate platform and an Australian northwest shelf were entered here first and taken out again the same day — they are *margins*, not flooded interiors, so they duplicated the shelf mechanism below and over-flooded 220 Ma by 3.3 points. **What belongs in this table is water standing on continental interior.**
- **A Pangaean shelf**, which is the other two-thirds. A shelf break sits 130–200 m down and tens to a couple of hundred km offshore, so a 20 km grid samples it in one or two cells and the coastline lands on the slope.

**The shelf's target comes from our own data, not from Blakey.** Measured on the raw PaleoDEMs the shelf fraction jumps 8.6% → 4.5% → 3.0% → 6.3% → 1.6% → 8.2% → 13.8% across 170, 180, 200, 220, 240, 250 and 260 Ma, while eustatic sea level slides smoothly from 83 m to 0. Shelf area does not do that: a seven-point swing between two adjacent frames is how the source grids were authored. So each frame is judged against the **median of its own ±70 Myr neighbourhood**, and the mechanism supplies only the shortfall. Blakey is then used to *score* that target, never to set it — mean absolute error 0.68 pp over 150–250 Ma.

Two things the solver had to learn, both from measurement:

- **The weight sets which ground floods, not how deep.** Blending toward a shelf depth in proportion to a weight shaves two metres off everything near the coast at weight 0.02, so any land already within two metres of sea level becomes "shelf" — the response was a staircase, stepping 6.3% → 11.2% in one increment. The weight is now an elevation ceiling, and area grows smoothly with it.
- **Flood only if it helps.** On some frames the smallest expressible flood still overshoots: the 220 Ma grid carries ~5% of the globe as coastal land within *fourteen metres* of sea level. Where flooding would land further from the target than leaving it alone, the frame keeps what it has — which is right anyway, because land that close to sea level is the grid being vague about a coastline, not a shelf waiting to be revealed.

| shelf sea vs Blakey | before | after |
|---|---|---|
| 150 Ma | −2.6 pp | **−0.7** |
| 180 Ma | −3.6 | **−0.7** |
| 200 Ma | −5.0 | **−0.9** |
| 240 Ma | −6.4 | **−0.4** |
| **mean over 150–250 Ma** | **2.80 pp** | **0.70 pp** |

No age was made worse, and the 0 Ma control is untouched at 9.0%. The Palaeozoic runs the *other* way — we draw 3–11 pp more shelf than Blakey from 260 Ma back — and is deliberately left alone: that is an open disagreement between two published reconstructions, not a defect to tune out.

### 5.3 The ocean floor

The largest subsystem. It is built on **crustal age**, and the reason that matters is worth stating plainly, because the model it replaced was wrong in a way no amount of tuning could reach.

The old model asked: *how far is this point from the nearest spreading ridge right now?* Nature asks nothing of the sort. Every parcel of ocean crust was created at a ridge at a particular moment and has been carried away ever since, and what it carries is a frozen record of the ridge **as it was**. Three things followed from getting that wrong, and all three were visible on screen:

- **Fabric orientation was wrong away from the axis.** Abyssal hills lie parallel to the *isochron*. Keyed to the present ridge they swept round it in arcs, where a real chart combs dead straight.
- **Fracture zones could not persist.** The scars that cross a whole basin on a real chart are *material lines* — one transform's entire history, frozen into the plate. Ours were Voronoi boundaries of the *present* segmentation, rebuilt from nothing every keyframe, so they could never be older than the frame they were drawn in.
- **The coordinate's gradient collapsed with range**, which marbled the far field into contour loops and then left it blank once that was capped. Real abyssal hills stay ~5 km apart from the axis to the trench; only their *amplitude* decays, as sediment buries them. Distance conflates spacing with amplitude. Age does not — its gradient is 1/(spreading rate) and does not decay.

**Two sources of age** (`crustage.py`, `realage.py`), fused in the gradient domain (`oceanage.py`):

| | |
|---|---|
| `crustage.py` | Isochron model. Crust at time T with age A sat on a ridge at T+A, so carrying that ridge forward to T on each flank's own plate *is* the isochron of age A. Matched per plate — a global nearest-isochron search puts a 180 Myr line beside a 20 Myr one and tears the field. |
| `realage.py` | The surveyed grid (Müller et al. 2019) carried backwards. A cell whose age today is A0 existed at T iff A0 > T. |

Measured against the surveyed grid the isochron model correlates only **0.41** (median error 33 Myr) — Merdith is built to get *continents* right across a billion years, and its Cenozoic ocean detail is coarser than a model made for the purpose. So real data is used where real data exists, and the division is forced by the geology rather than chosen:

| T | surveyed | | T | surveyed |
|---|---|---|---|---|
| 0 Ma | 55% of globe | | 100 Ma | 17% |
| 40 Ma | 38% | | 150 Ma | 4% |
| 80 Ma | 21% | | 180 Ma | 0.7% |

Past ~180 Ma essentially no ocean crust survives, so there is nothing left to reconstruct and the model carries it alone. The two are blended by spreading the *difference* rather than the values — preferring one where it exists would put a step of tens of Myr along the edge, and since depth goes as √age that step would draw itself on the sea floor as a wall.

**The future** is not extrapolated. Asked for a negative time pyGPlates does not refuse — it runs Merdith up to 250 Myr past the end of the model and returns a complete, plausible-looking field in which every number is invented. Instead the future carries today's age field on the same plate maps the future *terrain* uses (§5.1b), plus elapsed time; unclaimed ground is new ocean, young.

**What falls out of age:**

- **Depth** — half-space cooling on real age, so basins sit at the depths their crust has earned.
- **Fabric orientation** — the isochron tangent, correct everywhere.
- **Fracture zones** — an age offset measured *along* the isochron, over a finite baseline (the tangential component of a gradient is identically zero; the first version of this returned nothing at all for exactly that reason).
- **Sediment** (`sediment.py`) — pelagic accumulation is rate(latitude) × age, which could not be computed at all before. Against the turbidite wedge off the margins, and against the 50–300 m of relief it has to bury. Where accumulation wins, the floor is a plain. Calibrated to published thickness grids: mean 451 m, plains 17%, hills the majority. Verified by the Bengal and Indus Fans appearing unprompted either side of India.
- **Seamounts** (`seamounts.py`) — a population of discrete cones, power-law heights, born at ridges, subsiding with their plate, planed into guyots where they reached the surface. ~6,300 above the 1.2 km this grid can resolve.

**Still baked from the ridge network**, and correctly so — these describe where the ridge is *now*: the axial valley, the along-strike segment structure (inflated centres, nodal basins at segment ends), trenches with their outer rise, and oceanic plateaus.

**Per pixel, in the shader:** abyssal hills as three self-similar sets of **tilted fault blocks** keyed to the companded age coordinate, with power-law throw and en-echelon breakup; submarine canyons cut downslope on the continental slope.

### 5.4 Climate

`render.py`, `climate.py`. Biomes are not painted on by latitude; each frame runs a small climate model.

- Prevailing winds by latitude — tropical easterlies, mid-latitude westerlies, polar easterlies.
- Moisture advected downwind: air recharges over ocean and dries across land, so **continental interiors go arid on their own** and Pangaea grows a genuine desert heart with monsoonal windward margins.
- **Orographic rainfall** and rain shadow — the Atacama and Patagonia fall out of the model, not out of a lookup table.
- Vegetation from rainfall against evaporative demand, so cold dry Siberia is taiga while a subtropical plain on the same rainfall is desert.

Era state (temperature anomaly, ice lines, vegetation, aridity) is literature-informed. **The ice lines are not decoration**: `render.glaciation()` turns the equatorward line into the temperature threshold the shader glaciates at, so each line is a claim about how much of the world was under ice — and `ice_audit.py` checks that claim against the area the app actually draws. Six were corrected the first time that audit ran.

### 5.5 Surface processes

`build_surface.py`. The app knew where the ground was and how much rain fell on it, and nothing about what the water then did. This derives drainage from the topographic lows of the reconstructed terrain weighted by rainfall: narrow incised lows render as channels, broad wet flats as marsh, the same at a coastline as delta plain. Plus substrate (a billion-year-bare shield is not a filling basin) and fetch.

Ancient river courses are not known, so none are drawn from a map. As a check, the same method on the present-day DEM places channels in the real Himalayan valleys draining to the Bay of Bengal.

**Sand seas** (WP-10 B5, the erg half). An erg is a corduroy, and its lineation follows the resultant wind. The climate model's winds are zonal by latitude band (`fetch` above), and a surface wind is turned by the Coriolis force, so the trades blow from the north-east and the westerlies from the south-west: the *line* is NE–SW everywhere north of the equator and NW–SE south of it, which is the trend of the Rub' al Khali's uruq and of the Kalahari's and the Simpson's dunes. The shader smears value noise along that line at two scales — 11 km cells for the dune-field corridors that survive at continental zoom, and 5.8 km cells over ±5 cells for the dunes themselves, ridged into sharp crests and faded in by the pixel footprint — as tone (crests light, interdune corridors dark) and as slope in the shading normal. The direction comes from the present latitude, the pattern is welded to the crust, and the erg mask (dry, still, flat, and a sand-sea body) is unchanged — which is the open item: the body is a crust-locked noise, and drawn as a mask (`?show=1`) it is zero over the whole Arabian peninsula and, on Tibet, on only in the Tarim. `?erg=0` switches the lineation off, `?erg=K` scales it.

Lakes are baked separately (`bake_lakes.py`, `bake_present_lakes.py`) and the geologically young ones are handled explicitly: the Great Lakes are ~14 ka old, and interpolating them out of the present frame left them sitting there in the Pliocene, 4 Myr either side of today. A second present-day lake field *without* them is swapped in outside the window they actually occupy.

**Three rules decide which basins keep water (3.15).** *An overflowing basin is breached*: a keyframe is millions of years, and an outlet that carries a continental river cuts down, so a basin whose budget supports more lake than lies below its spill, and at least `BREACH_Q` = 600 cells of it, keeps only its deep tectonic core. Filling them to the lip had put 845,000 km² of shallow lake in the Congo and 419,000 in the Amazon at 5 Ma and the blotchy lowland lakes of the future; the breach is set by discharge, not overflow alone, so a rift lake's modest overflow (Tanganyika 160 cells, the soda lakes 265) does not trip it. *A deep floor needs a wet catchment*: the permanent fill of deep basins scales with the catchment's humidity index up to `HUM_DEEP` = 0.30, so a 130 m desert basin is no longer flooded to a tenth of its depth. *The record outranks the sky where it names a lake*: within a `lake` label's window, the basin under its plate-tracked position keeps its full deep floor, is not breached and keeps bodies of any size (the climate solve runs dry over interiors, the trade that keeps Pangaea a desert). Water under the record's own lake labels went 29 → 25 → 28 label-keyframes with that rule, Pebas at 10 Ma newly wet; Uinta at 50 Ma, Baikal at 30 and Tanganyika at 10 keep small lakes at the edges of their windows. The rule authors nothing -- a basin the DEM lacks holds nothing -- and it reads the tracks from `web/labels.json`, so labels are built before lakes. Shores are measured against the σ-1 surface, not the 8-bit one, so a lowland lake's edge follows a contour instead of the terrace outline. Lake cover roughly halves at most ages (+250 Myr 0.41 → 0.17% of cells, 150 Ma 1.02 → 0.30%).

### 5.6 Events, features and life

- `paleo_tracks.py` — impacts, large igneous provinces, labels, the epeiric seas and the plume chains are catalogued where we find them *today*, and the crust has travelled. These are reconstructed along **real plate rotations** — Scotese's PALEOMAP, the frame the terrain itself is drawn in (§5.1). The previous approach advected them on the block-matched motion grid, which freezes over featureless ocean and has a poleward bias past 250 Ma, so an ocean crater sat still while its plate moved out from under it.
- `provinces.py` — the biogeographic province each label sat in, at every age it is drawn, emitted as runs. What stopped 235 of 336 cards showing one global list; see §9.
- `hotspots_cat.py` — the 53-plume catalogue and the subsidence law that turns it into islands, atolls and guyots; see §10. Both this and `provinces.py` are two-line bridges to `Deep Research/modeling/`, which is stdlib-only on purpose so `build/` can import it rather than keep a second copy that drifts.
- `features.py` — volcanic provinces and era labels with age windows. A flood basalt is an eruption for a moment and a **landform** for far longer, so each province stays on the map as long as it stood as high ground. The Deccan still holds up the Western Ghats; CAMP, the largest of them all, was buried in its own rift basins almost as it erupted and is a landform essentially nowhere.
- `life.py`, `add_*_life.py`, `add_present_biota.py` — biomes and the curated regional fossil record (`life_data.json`), with terms chosen to suit the period: no grassland before the Cenozoic, and before land plants the terrestrial world is microbial crust and bare regolith.
- **The taxon registry and the card composer** (2026-09) — `build/taxa/*.json`, `biota.py`, `biota_forms.py`. Every organism the app can show is declared ONCE: what it is (a body `form`, which alone decides its drawing), when it lived (`fad`/`lad`), and where (`range`, in present-day CRUST codes, optionally sliced by time). A fossil lies in the crust its animal lived on and a label's crust has a present-day address, so "did it live here" is a comparison of present-day codes and does not depend on the plate model. `biota.compose()` builds each label's card per whole-Myr age from three sources in order — the label's curated list (authority over place, none over time), its province's markers, then whatever else the registry places on this crust now — filtered by age, crust, habitat, palaeolatitude and the taxon's own range within the region, and balanced on purpose into Fauna / Flora / the rest. It ships as run-length-encoded `cards` in `life.json`. The contract for authors is `build/taxa/SCHEMA.md`; new organisms are written as compact batches in `build/taxa_src/`.
  - **Finer than a region code.** The codes are continent-sized (`na-w` is Alaska to Baja), so a narrow endemic carries a `box` in present-day lon/lat and a label carries a footprint (`biota.label_point` + `label_reach`, anisotropic for long ranges). Continents and whole oceans ignore boxes; everything local obeys them. `avoid` names labels outright where a point and a reach cannot separate neighbours. `build/taxa_src/ranges_within_regions.py` holds all of these refinements in one reviewable table.
  - **The label's SETTING is dated.** `SUBMERGED` makes sea cards of labels typed for their tectonics whose surface is water (oceanic plateaus; the Red Sea from 20 Ma, the Gulf of California from 7, Mauritius before its volcano at 8). `LABEL_HOME` may be time-sliced: a microcontinent is its parent's crust until it leaves and an ocean island after. `HABITAT_SINCE` gives blocks and basins the climate they have had only recently (the Tarim Block is desert since ~5 Ma). Ice-age ground poleward of 70° is tundra and ice whatever the type says.
  - **Three rules about "everywhere".** A land taxon ranged `cosmo` does not reach a home that is ocean basin only; after 34 Ma nothing reaches Antarctica unless its author named `an`; polar cards take no taxon on trust. See SCHEMA.md.
  - **The placement review.** `audit_biota.py --placements <age>` prints every composer-chosen taxon → the labels it lands on at that age. Read by eye at 0, 3, 20, 50, 100, 150, 250, 300 and 400 Ma it found what no rule could: endemics leaking across a continent-sized code, lineages shown before they reached a continent, lowland forms on the ice. Run it after any large registry change.
  - **Curated lists that cross a realm.** Overlapping curated spans are merged (`curated_at`). A curated land or air taxon on a sea card (Archaeopteryx at Solnhofen) shows under "On its shores and in the air above it"; a curated sea taxon on a land card after 385 Ma (Basilosaurus in the Fayum) under "In the seas across it". The model never invents either.
- `taxa_src/fetch_evidence.py` — attaches the PBDB's record (classification, robust dates, occurrence regions) to every entry lacking one, so `biota.py --check` cross-examines a new batch and not only itself. The batch writer preserves what it attaches. `taxa_src/recode_regions.py` re-bins that evidence under the current region table from the cache, offline, so a split code is checked by the record the same day. `taxa_src/upgrade_curated.py` replaces the class-level names in the curated spans (`life_data.json`) with the registry's genera of that group that were alive and at home on the label, by the composer's own place rules; the curated prose stays with the first genus.
- `pbdb.py` — a cached Paleobiology Database client: classification, first/last appearance (4th–96th percentile of occurrence midpoints; the raw extremes are outliers and coarse bins) and occurrence regions for every registry name, used by `biota.review()` to cross-check form, range and place.
- `audit_biota.py` — replays every card the app can show (38,036 label-ages) from the SHIPPED `life.json` against the registry, plus a present-day DEM check that no label drawn under deep water lists land life. Wired into `audit_all.py` (§6). `--ledger` and `--sheets` write review documents to `build/verify/`.
- `verify_cards.py`, `verify_icons.py` — render real cards and icon contact sheets to PNG under headless Chrome by lifting the app's OWN card functions out of `app.js` verbatim, so the check is of the shipped source text without a ten-minute software-WebGL boot.
- `build_silhouettes.py forms|registry`, `fix_form_icons.py` — PhyloPic silhouettes per body form and per taxon (CC0/PDM/CC-BY only, genus-matched), pinned picks and hand-drawn icons where PhyloPic has nothing that passes "cover the caption, name the group".
- `audit_labels_full.py` — systematic label audit across terrain, debut age and drift, because a label must track the *same feature* as it evolves rather than merely sit at fixed coordinates.

### 5.7 Rendering

`web/shaders/` holds the GLSL: `VERT`/`FRAG` (globe and map), `LFRAG` (the sheet path, §5.9), `CVERT`/`CFRAG` (clouds) and `PVERT`/`PFRAG` (the time preview, §5.11); `check_shader.py` packs them into `shaders.js`. The fragment shader decodes and interpolates the fields, then recomputes temperature, relief, biome colour, water, ice, sky and the ocean fabric per pixel.

**The clouds (since the Atlas port, September 2026)** are NASA's *Blue Marble: Clouds* — a multi-day composite by Reto Stöckli (NASA/GSFC), reduced to a 4096 × 2048 cloud-density scalar in `web/imagery/`, provenance in `nasa-clouds.json` — sampled as one continuous field in coherent transport (0.004 rad per weather second, a bounded latitude shear, gently varying deformation, never accumulated strain and never a crossfade between phases). The selected era adapts it, not the other way round: the shader reads the same elevation and rainfall pair the terrain is drawn from (the terrain material's own uniform objects) for a land mask and a broad land-normalised wetness that modulates optical depth gently, and `uEra` shifts the arrangement. Rainfall is land-only, so an ocean zero is never read as dryness. Three meshes share one texture and one weather clock: the shell at 1.014 over the globe, a shadow shell at 1.0085 (between the highest displaced peak at full exaggeration and the clouds; both ride the exaggeration lift), and a plane over the flat map. Since the port's second round the deck rides the running timeline too: its transport is on the weather clock, its arrangement follows the era's land, rain and ice as the continents move, and a slow synoptic gate — a three-dimensional lattice noise drifting through the weather clock, about a minute from clear to overcast at a point, moved gently by the era as well — thickens, merges and dissolves cloud masses while the satellite structure inside them keeps its fronts and spirals. A soft zonal climatology underneath (the tropical convergence band, the mid-latitude storm tracks, the clear subtropical highs, the three bands the old procedural clouds were built from) sets where the deck is likely, as gains and never as masks; a snowball world loses most of it. Playback waits for a pair's core before advancing (§5.11), so the clouds never see a half-arrived world. Clouds thin to 55% at the closest zoom instead of retiring. Across ancient and future eras it is satellite-derived visual structure with illustrative climate adaptation, not reconstructed weather for any date.

---

## 5.8 Loading

Fields are fetched **when they are wanted**, not up front. The loader used to await all 1,506 of them — six fields at each of 251 keyframes — before the globe appeared: measured, **148.8 MB and 17.9 s on localhost with a warm cache**, which is fetch and decode alone, before a byte crosses a network. What the opening frame needs is the keyframes it interpolates between: 12 files, about a megabyte. Time to a usable Earth went **17.9 s → 0.37 s**, and the render is bit-identical (same SHA-1 on a pinned-`uTime` capture).

Three things already in the architecture made that a loader change rather than a rewrite, and they are worth preserving:

- `bindTextures()` is written `if(ea) … if(eb||ea)`, so a keyframe that has not arrived keeps the previously bound texture instead of binding null.
- `getTex()` creates GPU textures lazily behind an LRU cap, so residency was never tied to how many images were in memory.
- every CPU-side reader of the elevation raster goes through `elevField()`, which returns null for a frame it does not have — and every caller already handled that, because a `_w` or `_o` file has always been allowed to be missing.

The background fill re-centres on every completion: it asks each time for the nearest wanted keyframe to wherever the viewer is **now**, so scrubbing re-aims the queue instead of waiting out a plan made before they moved. Four concurrent — enough to saturate a connection, few enough that a frame someone is waiting for is not stuck behind speculative ones.

**The broker (since the Atlas port, September 2026; `web/loader.js`, tests in `build/test_loader.mjs`).** Every field, sheet and imagery fetch goes through one bounded queue: the same URL is one request however many callers want it, the keyframes the viewer is at outrank everything, and a seek cancels queued *and in-flight* requests for keyframes it left behind (`retargetLoads()` in `loop()`), so a run of jumps starts on the new pair at once instead of behind the tail of the old one. The pump's neighbourhood is bounded everywhere now — paused, three keyframes each way; playing, as many keyframes ahead as the speed covers in a *measured* fetch, a *measured* decode and two seconds of slack (3 at 3 Myr/s, 5 at 10 on a fast link, never more than 8), one behind; two on a metered link or a battery — rather than the whole timeline on mains power. Only an HTTP 404/410 marks a field absent at a keyframe; a timeout, abort, 5xx or network failure is retried after three seconds, and a superseded request is no outcome at all (the old loader recorded every settled fetch as tried, so one dropped packet made a field permanently missing until reload). An exact keyframe age now binds that keyframe alone (`frameAt`, binary search): the old scan answered the next younger keyframe and t = 1, so a marker jump bound the neighbour's interval fields (§7.16). And a cold seek no longer leaves the previous world on screen: §5.11.

`FIELD_V` (bumped by hand, unlike `DATA_V`) busts the texture cache when the fields change but keep their names — as they did when the elevation grid doubled.

### 5.9 World sheets and the lite path

Since WP-10 (September 2026) the terrain shader no longer has to run per pixel per frame.
A **world sheet** is one keyframe's whole shaded world: the same fragment shader rendered
once into an equirect render target (`uMapProj = 2`) with the ocean mask written into
alpha. A second, ~80-line **lite material** then draws the globe and the map from two
sheets per frame — each carried toward the other on the displacement warp exactly as the
keyframe fields are, blended by `mixf`, with the interpolated height deciding which sheet's
colour a shoreline pixel takes, so the coastline still migrates instead of dissolving — and
adds only the terminator, the limb and the schematic tint on top. Measured against the live
shader at the zoom where it engages, the difference is 1.2/255 mean; the cost is a few
texture reads a pixel.

- **A bake waits for every field kind of its keyframe, and a kind the timeline declares
  absent counts as settled** (`_sheetKindsResident`, fixed 2026-09-25): the oldest keyframe
  has no `_v`, and until then the 1000 Ma sheet waited out its in-page timeout and
  `bake_sheets.py` its whole deadline after that, for a file that was never going to come.
- Sheets are **baked in the app** in sixteen strips across frames (never one hitch), for
  the current pair and the next keyframe in the playback direction, from a small pool of
  render targets. Or they are **shipped**: `build/bake_sheets.py` drives the app headless
  on a real GPU, bakes all 251, encodes them to AVIF (alpha kept) in `web/sheets/` with a
  manifest, and the app loads those instead of baking. A shader change invalidates the set:
  re-run the script (a minute of GPU, ten to twenty of encode) and bump `SHEET_V`. **Two
  sets ship since the port's second round (2026-09-07):** `sheets/` is 4096 wide, what the
  app draws from on a desktop (a 4096 sheet is 76 MB of bitmap and mipmapped texture, so it
  holds six of them instead of eight), and `sheets2048/` is the lean set the ambient page
  keeps and a constrained device takes; `bake_sheets.py --width 2048` refreshes the latter
  into `web/sheets/`, to be moved aside by hand. The preview atlas (§5.11) is built from the
  4096 set and `build_site.py` refuses to ship it stale.
- The path switches on **automatically** once a screen pixel covers about half a sheet
  texel (`?lite=1|0` forces it, `?sheet=N` sets the bake width, default 4096, 2048 on
  low-memory devices, `?bakefull=1` bakes a sheet in one frame, `?noshipped=1` ignores the
  manifest). A scrub keeps the live path. `?perf=1` shows which path is drawing. **Eager on a
  slow GPU** (round 2): once the governor has stepped the render scale down, or the quality
  is pinned below Full, the sheets engage from a quarter of a texel per pixel: a pre-shaded
  4096 sheet magnified up to four times is sharper than the live shader at half resolution
  and a tenth of its cost, which is what makes wide-zoom playback smooth on the M1's 5K
  display. The wide view the owner reported as "unfinished" was the 2048 set at 1.75×
  magnification on the stepped-down scale.
- Not carried by a sheet, by design: climate uniforms dissolve across an interval rather
  than interpolate; the Messinian drawdown is held off (a basin drained for two frames must
  not fade over ten); the sea-surface sheen is frozen; keyframe 0 carries the Holocene lakes.

**`ambient.html`** is the background build: a slowly turning Earth with time running,
drawn from the shipped sheets and `_v` only (since 3.39 the 4096 sheets, ~200 MB for the whole
timeline; the 2048 set, ~50 MB, on a small or saving machine) — no terrain shader, no field decoding, a few per cent of a laptop GPU. `?speed=` (Myr/s,
default 2), `?spin=`, `?fps=` (default 30; 10 under `prefers-reduced-motion`), `?age=`,
`?ui=0`, `?clouds=0`, `?weather=0`, `?paused=1`, `?turn=0`. It runs as a tab, a screensaver (any WebView screensaver pointing at the URL) or a
wallpaper. **Since 2026-09-08 it is the only ambient view:** the app's Ambient button opens it in
a frame over the app's window at the current age and play state (the app's loop idles beneath),
and its chrome is a few small things — Close (back to the app, carrying the age and play state it
reached; Escape does the same) and Full screen at the top left, **Time** and **Rotation** (each stopped and started on its own, space and R; the weather
keeps moving; dragging turns and tips the globe, §5.49) and the geological eras from `eras.json` at the top right,
each a jump to the start of that era, playing or paused, with the current era lit. `?ui=0` hides
the chrome and the readout for a screensaver. The former in-app ambient mode (this view with
its chrome hidden) is gone. **It carries the app's clouds:** its shaders live in `web/shaders/ambient__*.glsl`
(validated with the app's by `check_shader.py`, which emits the noise reader into `shaders.js`
for it), and `ambient__ACFRAG` is `index__CFRAG` with the land and wetness read from the sheets'
own colours — blue water, green wet land, tan dry land, white ice, through a coarse mip level —
since the page ships no fields (an illustrative arrangement, registered in MODEL-GAPS.md); the
same transport, zonal climatology, synoptic gate and snowball damping, on the page's own weather
clock, no shadow pass. Its sheets and the cloud image upload in strips, two a frame and eight
while the picture waits, so a keyframe crossing no longer hitches; and its frame cap now advances
time by the interval since the previous *draw* — the old cap used the previous *tick*, so time
ran at half the slider and rotation and age stuttered whenever the skip pattern broke.
**Measured** (the M1, `build/verify_run.py` driving `_verify.html?ambient=`, 20 s at the default
2 Myr/s from 300 Ma, the frozen old page through the same driver):

| | old page | new page |
|---|---|---|
| draw cadence at the 30 fps cap: median / p95 / max | 48.5 / 50.1 / 51.9 ms (23.6 draws a second) | 33.3 / 35.1 / 35.4 ms (30.6 a second) |
| time actually advanced on a 2 Myr/s setting | 15.9 Myr in 20 s (0.79 Myr/s) | 40.8 Myr in 20 s (2.04 Myr/s) |
| draws over 60 ms; frames held for a sheet | 0; 0 | 0; 4 of 855 |
| clouds | none | up from the first sheets, weather clock +28.5 s in 20 s, no shader errors |
| the same with `?clouds=0` | — | 33.3 / 35.2 / 35.4 ms, 0 slow draws |
| at 10 Myr/s from 600 Ma (15 s) | — | 33.3 / 50 / 50.1 ms: one draw in twenty is a tick late while eight strips a frame feed a waiting sheet; 4 holds; 10.2 Myr/s |
| at the present, still, and at 100 Ma, still | — | 33.3 / 35.2 ms; `build/verify/amb_present.png`, `amb2_land.png` | Recipes that
need no packaging work: on macOS, WebViewScreenSaver (`brew install --cask webviewscreensaver`)
with the page URL plus `?ui=0` as its address, or Plash for a live wallpaper; on Windows,
Lively Wallpaper's "URL" source. All three show the page as-is, so `?speed=` and `?fps=`
tune the pace and cost from the address bar.

**Playback on the sheet path (2026-09-03).** Three things the M1 Mini review found. The sheets
of the next keyframes are requested ahead by speed — about two seconds' worth, two keyframes at
3 Myr/s and four at 10 — where one keyframe ahead was 0.28 s of slack at the old 18 Myr/s, less
than a fetch, a decode and a mipmapped upload. When the next pair's sheet is still late, time
**waits** for it (`_liteHolds`, capped at `HOLD_MS` — 3 s since the port's second round — so a sheet
that never comes cannot stop the clock; the terrain path waits the same way for the next pair's
core, `_fieldHolds`) instead of the path dropping to the terrain shader at full pixel ratio for the wide view,
which was the "smooth, then a burst of lag" on the Mini; ambient.html always did this. And
shipped sheets are bounded at `SHEET_KEEP` like the bake slots — they used to accumulate for
every keyframe visited, 11 MB of GPU texture each. `_verify.html?playtest=NAME&speed=10&secs=8
&sheetdelay=600` is the measurement: from localhost a sheet lands in tens of milliseconds and
nothing is ever late, so the delay stands in for a CDN round trip. Before: 69 of 437 frames on
the terrain shader, two path flips. After: 2507 frames, none, no holds needed; starved at
40 Myr/s and 1.5 s latency, still none, 66 held frames and playback continuing. Note the LOD
rule: with the 2048 set a screen at pixel ratio 2 reaches the sheets only near the widest zoom
(a texel must cover no more than about two device pixels), so on a Retina laptop the sheet path
is nearly dormant and the terrain shader is the picture; the 4096 set would engage it from
about zoom 2.

### 5.10 Mountains: the baked relief, the erosion relief, the orogen atlas and the fold coordinates

**The baked relief (the mountain round, second pass, 2026-09; `relief.py`, `lem.py`, `lem.c`).** The first pass (below) dissected the schematic envelopes per pixel and could not reshape them: the belts still read as symmetric tents at the zoom a globe is looked at, the future's as lumps -- and its 96 km octave drew valleys up to 1.4 km deep, several times what real terrain carries at that scale, which is most of what "clumpy" was. The relief now goes into the elevation field itself, for every upland older than 55–70 Ma and for the future's smooth belts (the deficit decides there), in three steps:

1. **The wedge.** Each belt's crest moves up to ~80 km toward its foreland (the side `build_foreland.polarity` chooses: lower, and not ocean), tapering to nothing at the belt's foot. The footprint and height stay the source's; the foreland flank steepens and the hinterland lengthens -- the critical-taper shape of real orogens. A symmetric tent is an authoring artefact.
2. **The drainage.** The belt at erosional steady state under uplift (`lem.steady`: stream power with n = 1 solved on the receiver tree, Braun & Willett 2013; a priority flood over depressions, Barnes et al. 2014; a threshold slope; the keyframe's own rainfall weighting the drainage area). The uplift-to-erodibility field is the belt's regional height, broad rather than tent-shaped, varied along the belt (massifs and saddles), skewed toward the thrust front and divided by a lithology noise plus the **thrust sheets** (below; in 3.13 rock bands keyed to the envelope's contours, retired); each cycle rescales it per connected belt so the eroded belt's regional mean stays the source's. This decides where valleys, divides, spurs and basins are.
3. **The amplitude.** The eroded surface is split into three bands (up to ~250 km) and each band's amplitude AND distribution are matched to real belts at the same regional height and regional slope, measured on the PaleoDEMs built on modern topography (0–30 Ma): standardised over a ~400 km window, mapped by quantiles onto the real distribution (heavy-tailed: kurtosis 18 in the finest band, where a steady-state network is near-Gaussian), rescaled to the real local rms. Tables `REAL_BANDS`, `REAL_Q`; `relief.py --calib`. A soft ceiling compresses anything above 6 km toward 7.2 (no 10 km cell on today's Earth stands much above 6.7), and closed hollows the synthesis made are filled so the lake bake does not scatter lakes through the ranges -- at the field's resolution and again at the half resolution and 8-bit encoding the lake bake reads (§7.37).

Every perturbation -- the seed roughness, the massifs, the lithology -- is a noise of the crust's own 0 Ma position (`_p` + `platerot.json`), so the same rock grows the same valleys at every keyframe with no chain between them, and a rebuild of one keyframe reproduces it exactly: consecutive keyframes' valleys correlate 0.46 after the warp, against 0.19 for the source's own. **Validated by a control**: today's belts blurred to an envelope and re-grown, beside the real ones in the app (Himalaya, Alps, Andes). What the control changed: a 60 km normalisation window (real relief is patchy; 400 km), tables conditioned on slope as well as height (at one height a plateau carries half a flank's relief), the full tails of the distribution, and no noise stripes along strike (they drew worms; bands keyed to the envelope's contours replaced them). **Under an ice sheet** the shader keeps only the regional slope (the ±137 km macro difference) and drops the bed's relief, fading to the bed at the margin: a sheet a kilometre thick low-passes its bed, and without this the Cryogenian snowball drew its baked ranges as dark ridges through the ice. Today's sheets are drawn by their DEM surface and are unchanged. After the bake the deficit in every baked belt is 0, so the shader's coarse octaves (below) stand down there and only its sub-grid octaves (12 km and finer) draw. Applied in `build_fields.export` and `reskin_seafloor.save_eo`, so any rebuild path carries it; about 30 s a keyframe.

**Thrust sheets and the range scale (the mountain round, third pass, release 3.14).** The ranges
still read as blotches rather than lines, and the control said where: orientation coherence in
the 1–2, 2–4 and 4–8 px bands 0.36/0.32/0.36 even with working sheets, against real belts'
0.38/0.44/0.53 -- right in the fine bands, short at the range scale. Three things changed, all in `relief.py`:

- **The strike potential** `u` (km across strike, rising toward the foreland; `strike_potential`):
  the belt envelope's across-strike axis, sign-made-consistent and fitted by least squares
  (`build_foldphase._solve`), cubic-upsampled. Sheets come in where the envelope has a strike
  (coherence 0.15–0.45) and, per family, not at a vortex's eye, not where they would alias, and not
  where the contours curl tighter than about one spacing at that family's scale (`family_gate`).
- **Three families of sheets on u** (`_sheet_family`): each sheet a gentle back climbing toward the
  foreland and a steep front, and each its OWN strength along strike -- a noise drawn per sheet
  index -- so ridges rise, run and pinch out en échelon (the Zagros' whalebacks) instead of running
  the length of the belt. Minor sheets 45 km apart in ~150 km lenses and major ranges 140 km apart in
  ~450 km lenses go into the landscape model's uplift and erodibility; sub-belts 300 km apart in
  ~1000 km lenses are structure. The first version divided u by a varying spacing and drew moiré
  and whorls (§7.31); the phase drifts are now a fraction of a cycle, added (§7.40).
- **The range scale is structure** (§7.42). The 2–4 px band mixes the major ranges into the model's
  own (`STRUCT_B2`, variance kept) and a fourth band, σ 4–8 px (~250–500 km), is laid from the
  sub-belts and calibrated to real belts -- local rms by regional height and slope (`STRUCT_BANDS`,
  by the method of `REAL_BANDS`, which it reproduces), distribution `REAL_Q3` -- in quadrature with
  what the envelope already carries there. Control after: 0.43/0.44/0.51.

The noise the relief uses is now evaluated in each plate's own 0 Ma frame and blended by value
(`Material`, §7.40); blending the coordinates had drawn sub-pixel stripes down every suture.
**Belt lakes**: the relief's own check reads the lake bake's view (8-bit, half resolution,
σ 1 smoothing), fills against the ocean as the lake bake does, and raises a new hollow to its spill
level; the lake bake keeps only basins the 8-bit field resolves (§7.39). Belt lake bodies at
300/400/700 Ma went 13/24/15 → 0/3/1; the survivors are the source's own deep basins (lakes made
by the relief: ≤0.007% of belt area). The future's belt lakes (1.3–1.4%) are the future terrain's
own basins, which the relief reduces by a fifth. **The shader**: a land hillshade by scale (the
regional tilt soft-compressed, `?hsC=`; a ±1-texel band above the quantisation level, `?hsF=`),
the erosion relief's fine octaves steered by that same fine gradient (`?eroS=`), `rug` as relief
rather than slope (§7.41), laterite only on low ground, and dune fields only in basins below
~1.5–2.6 km -- flat, dry, undrained crests had come out orange sand seas.

**The erosion relief (the mountain round, 2026-09).** The Palaeozoic and Precambrian ranges read as symmetric triangular prisms and the future's as smooth clumps, and the fields said why before the renderer did. Inside mountain belts the relief finer than ~60–90 km -- the band a range is made of: transverse valleys, spurs, massifs and passes -- measures, as a local rms at the same regional elevation, 84 m at 1 km and 176 m at 2.2 km in the present-day PaleoDEM; ~40 m at 100–200 Ma; 16–44 m at 300–400 Ma; 11 m in the generated Precambrian; ~23 m at every elevation on the +250 Myr belts. Scotese drew the older belts as smooth envelopes (where a range stood and how high), the future's were gaussians, and the hillshade lit each smooth envelope as two faces and a crest.

- **The deficit** (`relief_deficit.py`, the blue of `_f`): how much of the relief a real belt of that height carries -- `R_L1`, the mean absolute band value, measured on 0–30 Ma; an RMS read a schematic crest's one sharp line as rough ground (§7.34) -- the source never drew, below the real terrain's own lower quartile (0.55 of the median), so the present day and the modern-topography Cenozoic frames keep their own valleys (median 0 across 0–50 Ma), and it evens the source's own authoring noise (5, 15 and 25 Ma carry half the relief of 0, 10 and 20). Median over belts: 0.3–0.45 in parts of the Mesozoic, ~0.65–0.7 across 250–540 Ma, 0.75 in the Precambrian, 0.07 → 0.70 through the future. Tablelands score a deficit too (the Kalahari, the High Plains) -- relief alone cannot tell them from a schematic belt -- and are sorted out in the shader by how much relief there is to cut.
- **The relief** (`eroRelief` in FRAG): the erosion filter (Clay John 2018, Felix Westin 2023, Rune Skovbo Johansen 2026, written here from the published description). Each octave is a field of stripes running DOWNHILL, grown from jittered pivots blended as a phase vector; the next octave is steered by the slope of the terrain cut so far, so the finer gullies run down the walls of the coarser ones and meet them at an angle -- branching falls out of the steering. Eight octaves, 96 km to 0.75 km: the 96 km octave's transverse ridges are the massifs and passes along a crest, the 48 km octave the transverse drainage (outlets spaced about half a belt's half-width, Hovius 1996). Since the baked relief, only the 96, 48 and 24 km octaves are "coarse" (scaled by the deficit, so off wherever the field carries real or baked relief) and 12 km and finer are always drawn, steered by the field's own valley walls. Walls are planar (a rounded triangle wave), each pivot has its own spacing, weight and heading, and the depth varies along strike over ~450 km. Welded to the crust through the material direction, triplanar, so a valley rides its plate through playback (checked across an interval at mixf 0–1). The four coarse octaves are scaled by the deficit; the four finer ones exist in no field at any age and are grown everywhere mountains are. The depth is a share of the local relief (the envelope's rise over 60 km, or a crest's height above its surroundings), so a tableland is barely cut and a flank deeply; the steering is by the belt's own smooth slope, falling back to across-strike from `_t` on a crest line.
- **Handed to the normal once per pixel** with an analytic slope, because the hillshade stencil is blind in this band (iteration 62). Shaded at a gain that falls as the square root of the wavelength (`?eroN=`, default 100 at 96 km), and where the synthetic dissection carries a flank the envelope's own tilt is soft-compressed toward ~32° -- without that a smooth flank facing away from the sun is shade clamped at zero and no valley can show on it (§7.30). The relief's height goes into z (the snowline and bare rock follow the spurs), its height also into the albedo as tone (floors darker, crests lighter), it fades under land ice, and it may never carve new water.
- **What it replaced**: the isotropic grain in the normal fades to 30% under it (one system per band, §7.4), and the fold-axis compression of the detail noise is retired while it is on -- that compression was drawing fingerprint whorls round every high point in deep time (§7.31).
- **Cost** at 2560×1440 on the M1, live path, term on against `?ero=0`: within run-to-run noise. A first run read +0.4 ms (present-day Himalaya), +0.6 ms (300 Ma belt) and +2.4 ms (400 Ma belt); the final shader, measured while a rebuild loaded the CPU, read −0.4, −0.1 and −2.4 ms. Call it ±2 ms: the term replaces work it retires (the fold compression, most of the grain) about as fast as it adds its own. Knobs: `?ero=0` switches the whole term off (and brings the compression back), `?ero=`, `?eroN=`, `?eroF=`; `?show=10` the deficit, `11` the gate, `12` the height, `13` its hillshade alone, `14` the albedo alone, `15` the lighting alone.

The three per-pixel constructions that used to make the mountains (a ridged fBm in the
height, a `sin²(fBm)` tone band and a sine grating in the normal) are retired (WP-10 B1);
the register's iterations 51–77 had already measured that no orientation of noise produces
the organisation a range has. Ridge-and-valley now comes from a **model**, twice over:

- **The orogen atlas** (`build_orogen_atlas.py` → `web/atlas.webp`, 1.1 MB): twelve 256 km
  periodic patches eroded to steady state by a stream-power + hillslope model — six fold
  belts under striped uplift (ridge spacing 10–18 km, relief 1.0–1.6 km, phase drift and
  pinch-and-swell along strike), three dissected plateaus, three lowlands — stored as
  height and slope at 1 km per texel.
- **The fold coordinates** (`build_foldphase.py` → `_q`): the shader does not rotate a patch
  to the local strike — a patch rotated about a cell centre cannot follow a belt that bends,
  and cells meet as a quilt (measured in a numpy emulation of the first cut). Instead two
  potentials per keyframe, φ across strike and ψ along it, are fitted by least squares to
  the strike field of `_t`, and the belt patch is sampled at (φ, ψ). That is the land
  equivalent of keying the abyssal fabric to the companded crustal age: continuous by
  construction, so the ridges run along the belt and bend with it, with no seams.

In the shader the patch's height goes into the elevation (zero-mean, so snow lines, bare
rock and treelines see the ridges), its slopes into the shading normal (the hillshade
stencil is blind at 47 km), and its height into the albedo as tone (a lit ridge narrower
than a pixel averages away, a dark valley floor does not). All of it gated by the
age-relative shortening from `topo_fabric` and a 100–400 m floor. `?noatlas=1` switches it
off. Amplitudes were set on software GL at 960×600 and are the first thing to look at on a
real display.

Two things the gate alone gets wrong, and their model (WP-10 round 3):

- **A plateau's ranges are not in the DEM, and the comb was.** The belt gate opens on 94 %
  of the Tibetan interior. A DEM-driven envelope on `rug` (`reliefEnv()`, `?plat=1`) was built
  and measured out: box statistics said the 62 km slope separates interiors (0.55–0.77) from
  fronts (1.00), but drawn as a mask (`?show=4`) it is texel-scale speckle on a plateau, and
  multiplying the ridges by it re-textures them without quieting the basins; prominence at
  100 km says the Tibetan interior is a ±200 m undulation in a 6-arc-minute DEM. It ships off;
  the synthetic `basinEnv()` (`?basin=0`) remains the plateau model. What did move the plateau
  numbers was under the atlas: the fold-axis compression of the detail noise, retired
  nowhere in B1, was still combing the 40 % of `det` left under the eroded ridges. It now
  fades with the belt gate (§7.4: one system per band), which leaves band energy where it
  was and raises coherence in every belt measured.
- **An arc is not a fold belt.** `_t` carries shortening, and the Andes' Western Cordillera
  shortens as much as the Eastern, so both drew fold ridges; the western one is a chain of
  volcanoes on an ignimbrite plateau. `build_arc.py` bakes the belt type into the alpha of
  `_t` from what is already shipped — the trench segments of `plates_time.json`, the land
  mask of `_e` and the ocean-crust mask of `_o` — as the band 150–300 km behind a trench on
  the overriding side, where the point 400 km beyond the trench carries a spreading vector
  (the Nazca plate does; India, Arabia and the Persian Gulf do not, so the Himalaya and the
  Zagros stay fold belts). Where it says arc, the fold relief comes down by 0.9 and the
  dissection patches take the upland. The cones themselves want a volcanic patch in the
  atlas, which is the next model. `?arc=0` switches it off. `build_tectonic.py` and
  `rebuild_future.py` write the channel on every rebake; a `_t` without it decodes as 0.
- **The small-field stack (§7.17).** The terrain shader has 16 texture units on real hardware,
  and the per-keyframe fields had come to 20. `_t`, `_f`, `_q` and `_x` therefore share one
  1024×1024 RGBA texture per keyframe: `_f` in rows 0–511 at full width, `_t` in rows 512–767
  twice side by side (the read sits in the right-hand copy, so the dateline neighbours are the
  left copy and the wrap), `_q` at (0, 768) and `_x` at (512, 768). `stackFill()` composes it on
  the GPU as the bitmaps land — `texSubImage2D` through `copyTextureToTexture`, no canvas, so
  nothing is premultiplied and the 16-bit byte pairs survive — and it lives in `TEXCACHE` as
  `'s'+i` (4 MB, no bitmap) under the same budget and eviction as a field. A band one keyframe
  of the pair lacks is read from the other through `uStkSel`/`uStkSelB`, which is the per-field
  fallback the separate samplers had (frame 49 has no `_f`; age 0 reads frame 50's). The
  16-bit fields are read at exact texel centres, which the linear filter returns unblended.
  The warm-ahead pump composes the bands of the next keyframes' stacks the way it uploads
  the other fields, because the crossing-storm gate (`audit_perf.py`) counts every GL upload
  the crossing frame pays: a stack composed at bind time paid seven and failed the build.
- **The fold ridges ship OFF (the display review of 2026-09-03).** Looked at on the M1 at
  zoom 1.35, the belt patches read as symmetrical ribs laid over the ranges — in the Zagros
  and the Himalaya, in Tibet's basins (where `basinEnv()` made no visible difference), and
  faintly on the Andes' Pacific side even under the arc suppression; Pangaea's old belt read
  better than the young ones, which points at the erosion stage of the patches. That is a
  verdict on the model, not an amplitude, so `uFoldK` (`?fold=`, default 0) multiplies the
  whole belt relief through `atlasGate()` — ridges, tone, height and the noise fades under
  them — and `foldAt()` is skipped at 0. `?fold=1` is the round-3 look for the next mountain
  round to compare against. The plains dissection and the erg lineation were judged mild
  improvements at twice their first cut and ship at that: `gd*3.2` / `dr.x*0.32`, corridor
  `*6.0`, crest `*1.0`, `ampE=gErg*4.4`.

### 5.11 The Atlas port: the time preview, the ground cache, the temperature graph

Three things came over from Tectonic Atlas (September 2026), selectively — its lighter renderer, field subset and mesh caps did not, and the terrain shaders are untouched.

- **The time preview.** A seek to an age whose fields are not resident used to leave the previous world on screen under the new age until the pair arrived. Now `bindTextures()` keeps an explicit account of what the picture shows against what the age asks for (`APP.surface()`: `full`, `sheets`, `still`, `preview`, `stale`) and draws the requested age at once from a 4096 × 2048 atlas of 256 × 128 thumbnails of all 251 shipped sheets (`web/imagery/timeline-preview.webp`, built by `build/build_timeline_preview.py` from `web/sheets/` and hash-checked against them at every build). Within two keyframes a resident neighbour is the better stand-in (the scrub stepping of July 2026, now also for short jumps); where the pair's sheets are already resident and the footprint allows them, they are (their colour is the requested keyframes; the stale height can at worst turn a coastline pixel into a plain blend). The readout says *Loading terrain* while a preview or a still shows and *Refining detail* while a bound pair's other fields land. The preview has no height, no warp and no detail; it is loading feedback and is never the settled picture. **The core of a pair** (round 2): the switch from the preview to the terrain shader waits for elevation, rainfall, lakes, surface process and ocean structure of both keyframes and the interval's displacement and plate slots (`coreKinds`), not for elevation alone, which had put a new coastline over the previous age's lakes, drainage and abyssal fabric for the next second — the "unfinished frame". And **playback waits** for the next pair's core the way it waits for a late sheet (capped at 1.5 s, the decodes asked for at essential priority), so continents drift instead of snapping to a still and back.
- **The ground cache.** Paused with the weather moving, the terrain shader was being run over every pixel 24 times a second to redraw a ground that had not moved. `drawScene()` renders everything but the cloud layer into a render target of the canvas's own size whenever anything that draws it changes (`groundSig()`: age, camera, view, path, every bound sampler and uniform, overlays, quality, viewport), refreshes it one strip in sixteen per weather frame so the sea sheen keeps moving, and composites the clouds over it. Nothing is drawn at a lower resolution; with the clouds off or anything else in motion the cache stands down and the frame is rendered exactly as before, which is what keeps the cloud-off picture identical (`build/verify_diff.py`). Bounded at 96 MB of render target; `?groundcache=0` disables it.
- **The temperature graph.** The Conditions readout carries the timeline's `gmst` column across the whole span — 1000 Ma at the left, the present 80 % across, +250 Myr at the right — as a polyline through the 251 records (never a spline, which would invent overshoot) on a fixed −50…+40 °C scale that widens rather than clips. The marker, the value and the accessible description move with the age, and only then; the values are the inherited model's, the readout's caveats stand. Built once as a sibling *after* `#env`, which `updateReadout()` replaces many times a second.

- **Round 2 (the same evening): time that waits, and a sheet set the wide view can use.** The owner's screenshots at 608 Ma showed the wide view as an unfinished frame beside the close view, and continents that jumped while time ran. The wide view was the 2048 sheet set drawn at 1.75× magnification on the stepped-down render scale; the app now ships the 4096 set (§5.9) and engages the sheets eagerly once the governor has stepped down or the quality is pinned below Full. The jumps were time advancing into a pair whose fields had not landed: `coreKinds` (elevation, rainfall, lakes, surface process and ocean structure of both keyframes, the interval's displacement and plate slots) gates the switch from the preview, and playback **waits for the next pair's core on both paths** (`_fieldHolds`, capped at `HOLD_MS` = 3 s the way `_liteHolds` waits for a late sheet — 1.5 s let a loaded machine advance into a still; the preview gives up after 6 s and binds progressively). No frame moves time by more than 1.5 Myr (`MAX_STEP_MYR`, 0.3 of an interval): at the default 3 Myr/s the half-second cap on `dtT` already held it there, so only fast playback on slow frames now runs below the slider, smoothly, where a 300 ms frame at 10 Myr/s used to leap 3 Myr. Shipped 4096 sheets upload in sixteen strips — two a frame while the picture has its sheets, up to eight by the frame's length while it is waiting for one — the mip chain once at the end; a rule that scaled with the frame's length alone fed on itself, a slow frame allowing five strips that kept it slow. A shipped sheet whose fetch failed is retried and never baked in the app: falling through to the bake cost 1.8-second frames (four strips of an 8-megapixel terrain render each) in the first playback test, and `APP.sheets.status().bakes` now counts bakes, which a shipped site keeps at zero. And the crossing hitch playback had always carried went with this round: the 256 × 128 CPU elevation raster the labels snap to was drawn from the keyframe's full 4096 × 2048 bitmap on the spot, a 33 MB GPU-to-CPU read-back on the main thread once per keyframe (a crossing with no uploads at all cost 316–387 ms in the storm test, and one sheet-path playback frame in twenty was that size); `elevField` now builds it off the main thread from a resized decode of the same bytes, and readers get null until it lands, as they did while the elevation was in flight. The clouds ride the running timeline and evolve (§5.7).

**What it measured** (the M1, `build/verify_run.py` driving `web/_verify.html` on the real GPU, the frozen pre-port page through the same driver back to back; another session's headless Chromes shared the machine, so absolute frame times are an upper bound and the ratios are the result):

| | before | after |
|---|---|---|
| cold seek to full detail, 1000 → 0 / 300 / −250 / 700 Ma, warm localhost | 6.6 / 8.8 / 6.0 / 3.4 s, the previous world shown throughout | 0.56 / 0.24 / 0.24 / 0.24 s, the preview within 20–74 ms |
| the same with a 600 ms delay on every field fetch | 6.6 / 7.1 / 5.7 / 6.1 s | 0.83 / 0.90 / 0.94 / 0.93 s |
| fast-scrub release to render | 730 ms | 10 ms |
| keyframe-crossing storm gate | ≤ 2 uploads | ≤ 2 uploads |
| playback coherence at 18 Myr/s (`uWarp`/`uMat` live) | 100 % | 100 % |
| sheet-path playback, 10 Myr/s, 600 ms sheet delay | 0 held frames | 5 of 2760 |
| working set over 90 s of far jumps | 949 MB cache, ~460 pinned, flat | the same, plus 139 MB of imagery (preview 64, clouds 75) |
| frame p50 at 2560 × 1440, orbital, clouds on / off | 355 / 343 ms | 344 / 328–346 ms direct; **56 ms** paused with the ground cache |
| frame p50, Himalaya at 1.35 / Andes tilted 55° | 352 / 316 ms | 350 / 307 ms direct; **29 / 30 ms** with the cache |
| cloud-off frames old against new: orbital, map, close at 2.5 Ma | — | 0.06–0.18, **0.00**, **0.00–0.03** of 255 mean |
| cloud-off close frames at exactly 0 Ma | — | 1.2–12.9 of 255: the exact-keyframe binding (§7.16), not the renderer |
| cloud motion, fixed camera: present Globe 20 s / 300 Ma Map 15 s / +250 Myr Globe 15 s | — | 25.6 / 19.7 / 20.5 of 255 mean in the crop (Atlas's own reference pair: 23.7 over 23 s) |
| round 2: the wide view at 608 Ma, zoom 3.9, sheet path against the live shader | 2048 sheets at 1.75× magnification on the stepped-down scale | 4096 sheets: 2.2–3.0 of 255 mean |
| round 2: cloud evolution, fixed camera 60 s at 300 Ma | — | 19.4 of 255 mean; masses reorganise, not translate |
| round 2: cold seek to a full core (all seven kinds) 1000 → 0 / 300 / −250 / 700 Ma | elevation alone in 0.24–0.56 s | 1.42 / 0.58 / 1.20 / 1.47 s, preview within 26–107 ms |
| round 2: playback on the sheet path, 3 / 10 Myr/s, 20 / 15 s | 21.2 fps, 50 ms a frame at 3 Myr/s (2048 sheets, no clouds) | 12.8 / 10.7 fps, 67 / 67 ms median (4096 sheets, clouds on every frame); 0 pair jumps, 0 mix-fraction snaps, 0 path flips, 2 / 12 held frames; the weather clock advanced 16.8 s of 20 |
| round 2: playback at zoom 1.6, the terrain path's zoom, 3 / 10 Myr/s | 0.7 fps at 1.55 s a frame, the terrain shader throughout | 2.5 / 3.1 fps, the sheets three frames in four once the governor stepped down; 0 jumps, 0 snaps, 1 / 3 held frames |
| round 2: the same with a 600 ms delay on every field fetch | — | 2.7 fps, 0 jumps, 0 snaps, 5 held frames |
| round 2: the wide view at 608 Ma, quality auto, 3 Myr/s | — | 12.1 fps, 83 ms median, 0 jumps, 0 snaps, 0 flips, 2 held frames |
| round 2: the most one frame moved time at 10 Myr/s | 5 Myr, a whole interval | 1.5 Myr |
| round 2: forced frame p50 at 2560 × 1440 on the sheet path — playing, clouds off / on; paused, cache off, clouds on; zoom 1.6 playing | 50 ms (2048 sheets, no clouds) | 25.7 / 29.1 / 24.7 / 18.7 ms |
| round 2: the keyframe-crossing frame (storm gate), three crossings | ≤ 2 uploads, time not recorded | 2.5 / 2.6 / 5.6 ms, 0 uploads (316–387 ms with 0 uploads before the raster fix; 355 ms with 8 before the warm rule was reverted) |
| round 2: in-app sheet bakes during playback on the shipped site | — | 0 in every run (the first cut baked a retrying sheet: 1.8 s frames) |
| round 2: smoke test | 32 / 32 | 32 / 32 |

The rAF frame interval of sheet-path playback (67–83 ms median here, against 25–29 ms for the forced frame) is the per-frame work of playback — the warm uploads for the terrain material, which binds on every path, two sheet strips a frame and the decodes' insertions — on a machine another session's Chromes were also using; one frame in twenty is 250–300 ms. Lazy binding of the terrain material while the sheets draw is the lever left.

### 5.12 Close zoom and colour (3.15)

At zoom 1.35 a pixel is ~0.85 km and a texel of the elevation field 8–11 pixels, so close zoom is whatever the shader invents below the grid. Drawn with the colour taken out (`?show=15`), the land was covered in soft 5–50 km clouds of light and shade -- the Po plain as thickly as the Alps -- with whole patches clamped flat at the shade floor. Four things made them, and none was a slope of any surface:

1. **The detail's slope was a difference of noise.** The land gradient differences base AND procedural detail over ±23.5 km; for the base that is a gradient, for the detail's octaves finer than the baseline it is two unrelated samples of noise. As the footprint shrinks (`gNearW`, 1 below a ~2.5 km footprint, 0 past 6; `?near=` `?nearK=` `?nearA=` `?nearB=`) the far taps read the base only and the detail joins through its own forward difference over ~0.7 of a pixel, at 0.35 of the base's exaggeration. Both latitude branches; set inside one, everything above 63° kept the clouds (§7.46).
2. **The grain was random tilts.** The land grain perturbs the normal with independent value noise at 44, 16 and 6 km: a pixel-wide texture at globe zoom, 20–50 px clouds at close zoom. The two coarse octaves stand down with `gNearW` and the 6 km one halves (`?ngC=` `?ngF=`).
3. **A shadowed flank was one tone.** `hs` clamps at zero, so every face turned more than ~51° from the light shaded exactly the floor. Land keeps 0.3 of the cosine below zero (`?shF=`), measured against the smooth normal the erosion relief is cut into (`nrmS`), so a smooth flank in shadow keeps its old floor and only the walls cut into it vary around it. Measured against zero, east Baffin went darker as a slab (dark pixels 0.1 → 4%).
4. **The relief below the grid was a fifth of real.** The erosion relief halved its amplitude per octave all the way down, which left the 6 km octave at ±60 m in the Alps where real relief inside a 10 km cell is ±400; the snowline, bare rock and treeline followed smooth contours. The sub-grid octaves now have their own spectrum: 12 km at 1.5× the old, 0.78 per finer octave (`?eroB=` `?eroR=`). The anti-alias ramp stays at 2.2–4.5 footprints (`?eroFa=` `?eroFb=`): 1.8–3.6 draws the 3 km octave at the closest zoom, and cost +3.5 ms a frame at 2560×1440 on the M5 Ultra (14.7 → 18.3 ms, median of three) for a finer grain on each wall. With the old ramp the new close-zoom frame measured the same as 3.14's (14.8 against 14.7 ms); mid and globe zoom draw from the sheets and are untouched.

**Colour.** The blocks on the Canadian prairie were the elevation codec (§7.44): AVIF transform-block edges carry ~1 code (0.96 against 0.31 inside a block, 3.1× at 16 texels), `rug` read them, and at the prairie's 350 m aridity-lowered treeline its bare-rock gate painted alpine scree in rectangles. Decisions by relief read `rugC` (1.5 codes allowed); the hillshade and the detail's amplitude keep `rug` (half a code), which plateaus need. And the band between the cold treeline and the one drought lowered now asks for a range's relief (`rugC` 0.30–0.60) -- past a cold treeline a hill is alpine, past a dry one only a mountain range is; a dry plain is steppe, and the biome colour already says so. The dry Andes keep their bare cordillera. **Arid basin floors are pale** (`?floor=`): flat dry ground standing below the mean of the four ±137 km taps takes a pale alluvium, paler toward a playa, under the ergs and hamada and off the high plateaus (2.2–3.4 km fade). The local-low test for marsh and rivers allows 1.25 codes for the same reason as `rugC`.

**What the renderer could not fix (fixed in 3.16, §5.13).** BC's ranges drew brown where they are forested to the treeline, the Ganges plain orange, and Tibet's snow sat on the plateau instead of the Himalayan crest: the present-day rain field read 0.024 over the Columbia Mountains (real ~0.30), 0.03–0.12 on the Ganges plain and 0.000 on the Himalayan crest against 0.005 on the plateau, so the ELA's aridity term was maxed on both and latitude alone put the snowline lower on the plateau. That is the climate solve's highland dry bias, and the lever that would fix it globally is the one that keeps Pangaea dry -- so 3.16 anchors the present day to observation instead.

### 5.13 The present-day rain anchor, and the herringbone (3.16)

**The rain anchor** (`build/rain_anchor.py`) is the delta method palaeoclimate work leans on: the model's error at the present is measured against observation and removed from nearby times in proportion to how like today they are. WorldClim 2.1's 1970-2000 annual precipitation (Fick & Hijmans 2017; 10 arc-minutes, in the git-ignored `data/worldclim`, never shipped -- its licence forbids redistribution) is area-averaged onto the rain grid and **quantile-mapped onto the model's own land distribution**, so the palette keeps the distribution it was calibrated on and only the geography of wet and dry changes. The correction is the log ratio of the two, smoothed over land at ~80 km: the model keeps its own windward and lee structure below that and takes the observed amount region by region. At age t the correction is carried to where the crust is (the slot raster `_p` and `platerot.json`, the shader's own rotations) and applied at weight 1 within 5 Myr of the present, fading to 0 by 35 Myr on both sides; `export()` and `bake_rain.py` apply it after the rain resize. Past 35 Myr the model stands alone, so Pangaea is exactly as dry as the user chose (`audit_biomes.py`, 2026-08-09). Against the 67 sites the shipped present day ranks at **Spearman 0.988** (the solve alone: 0.644), and `audit_biomes` now fails if the anchored field ever ranks worse than the model. The Columbia Mountains read 0.205 (was 0.015), the Ganges at Patna 0.240 (0.041), the Himalayan front 0.196 (0.015), Lhasa 0.051 (0.000): BC is forested, the Ganges green, and the glacier line is on the crest.

**The herringbone.** At close zoom the erosion relief's sub-grid octaves (§5.10, §5.12) drew short hard dashes, each running straight down the wall of the gully above -- fishbone on every flank (`?show=13`). Three causes, three levers (`uEroK3`, `?eroG= ?eroW= ?eroJ= ?eroC=`): each octave below 12 km was lit at the same amplitude ratio that gives it the relief the colour decisions need, which made its walls 1.56x steeper than the one above and the finest octave drawn out-shaded the rest -- it is now lit at 0.55 of the one above (its height is unchanged); its walls steered the next octave at 1.8x the flank's fall, so tributaries met their valleys square -- 1.0 below 12 km, so they slant downstream; and, the one that mattered (§7.55), at one cycle per pivot cell a gully's phase jumps every wavelength, because the strongest pivot changes every cell -- below 12 km a cell is two wavelengths across, at two cycles, with the pivots' spacing and heading jitter cut to 0.35 and the spacing varying by region (blocks of four cells share one, 0.8-1.25x) so a uniform slope is not combed at one pitch. The same nine pivots a pixel; the flanks now read as continuous valleys off the crests.

### 5.14 The Precambrian's own motion, weather that moves, subduction, the waterline, cards that vary (3.17)

**The Precambrian moves as its own terrain** (`build/build_preframe.py`). From 545 to 1000 Ma the terrain is generated from authored craton poses (`build_synthetic.PRE_KEYS`), but the warp (`_v`) and the crust frame (`_p` + `platerot.json`) had been baked from PALEOMAP's rotations -- another model, placing the same cratons 50-180 degrees elsewhere before 540 Ma. In every interval the continents slid the warp's way and snapped back at the next keyframe: the Tonian flutter. Both now come from the craton poses themselves (warp x -> P(a+5)P(a)^T x; frame M = Q P(540) P(a)^T, with Q PALEOMAP's own 540 -> 0 Ma rotation so the handoff is seamless), and everything derived from `_v` was re-derived. Material-coordinate jump at a crossing, 900 Ma: 16.5 -> 2.1; keyframe-difference spikes 3.6 -> 1.9. The Precambrian's names are placed on the cratons the terrain draws (`features.PRE_CRATON_LABELS`, `build_webdata.precambrian_label_pass`): labels on water 35 -> 2, both legitimate.

**Weather that moves** (`web/shaders/index__CFRAG.frag.glsl`, `uWind`). The cloud field is advected by a wind model -- trades, westerlies and polar easterlies with their meridional convergence and stream-function eddies -- and renewed in overlapping cycles, so clouds drift, form and dissipate instead of standing still (`?wind= ?wcyc=`). Orographic cloud is added where moist flow rises over high ground (`?orog=`). Stratocumulus decks (`?scu=`) form only where they do on Earth -- over deep water at the eastern edge of an OPEN ocean (the land share 8-38 degrees to the west must be small), with a coast upwind -- and are drawn as the same cloud, thickened, not as a layer of their own (3.18, §7.65): today California, Peru, the Canaries, Namibia and Western Australia; in the past the western margins of whatever continents the era has. The layer no longer drops while a keyframe is previewed, and fades out over 900 ms instead of vanishing. `?wind=0` is the 3.16 drift.

**The shelf break, crisp** (`build/shelf_edge.py`, the blue of `_w`). The signed distance to the -180 m isobath of a denoised bathymetry, drawn as a one-pixel antialiased edge at any zoom, with the slope below it narrowed toward the abyss; `oceanColour` reads it as `gShelfE/gShelfK`. The Caspian is restored at 0 Ma (`bake_present_lakes.caspian_ring/_depth`: 5,602 px, to 1,000 m in the south basin), and the present-day lake file's G channel is no longer a copy of R (it had flagged every lake as a dry basin since 3.15).

**Subduction** (`build/trench_field.py`, the alpha of `_f`; §7.57-7.60). The PaleoDEMs carry no trenches past ~5 Ma. A trench is drawn from a signed distance to its axis: read unwarped (a trench belongs to the boundary, not to the plate either side), the two keyframes' distances blended so one trench slides between its positions, and the profile -- trough 1-3 km below the floor it cuts, steep inner wall, outer rise, and behind an intra-oceanic zone a volcanic arc broken into edifices -- drawn in `baseElev`, so shading and colour both see it. The lines are Merdith's subduction zones carried into PALEOMAP's frame (to the present on the overriding plate, out again on PALEOMAP's rotation of the plate there) and snapped seaward to the foot of the margin slope; lines under 400 km are dropped and ends are rounded. The future uses its engine's own lines; the Precambrian has none. `?trench=0` turns it off. Cost: ~0.2 ms of shader math; a coastal close-up pays 1-2 ms more because the trench is real deep floor and gets the abyssal fabric. The belt-type channel of `_t` (`build_arc.py`) now uses the same carried lines: its past arcs had stood hundreds of km off their margins.

**The plate overlay in the terrain's frame** (`build/reframe_plates.py`, `build/pre_boundaries.py`). `plates_time.json` was Merdith's frame throughout: the Cordilleran trench ran down the middle of North America at 100 Ma. The Phanerozoic keyframes are rubber-sheeted onto PALEOMAP (continental ground placed by both models; a best-fit rotation plus the residual spread with a 700 km Gaussian, fading to the rotation in open ocean): trench vertices on dry land 24 -> 18% averaged, 33 -> 15% at 20 Ma. The Precambrian overlay is now generated from the craton model (plates = cratons and their nearest ocean, classed by the poses' relative motion), and a supercontinent moving as one plate gets its periphery as a ring of trenches.

**The waterline, natural** (`index__FRAG`, `uCoast`, `?coast= ?coastkm=`). Coasts were the zero contour of a ~10 km field, because procedural relief may not move the coastline. A first-order domain warp now moves it sideways by a coherent few-km fractal (40/20/10 km octaves, larger on hard ground, keyed to the material coordinate), only in the coastal zone (the 31 km taps must include land and sea): headlands and bays, never specks.

**Cards that vary** (`build/biota.py`; §5.6, §7.61-7.62). 378 regional genera (`taxa_src/mesozoic_regional.py`, `palaeozoic_regional.py`, `paleogene_regional.py`; registry 1,943), each dated to its formation, checked against the PBDB and boxed to its locality where the codes are continent-sized. A province's markers no longer all lead every card: one per fauna/flora section leads, chosen by a stable hash of the label (`PROV_LEAD`, `PROV_BONUS`); the rest compete as fill. The usage charge is one pass (`USE_*`), and candidates within `PICK_TIE` points of the best are chosen by the same hash, so neighbouring cards differ instead of all taking one taxon. Distinct card lists 6,173 -> 12,855; most labels sharing one list 16 -> 7; all gates at 0.

### 5.15 Wet coasts, clouds that form and dissipate, trenches that bow (3.19)

**The sea's rainfall, filled from the land** (`build/rain_fill.py`). Rainfall is defined on land and the sea stored zero, so every reader near a coast averaged that zero in: the texture's bilinear filter (a texel is ~26 km), the five-tap blur, and above all the moisture warp, which moves a lookup up to ~10 degrees where the air comes off a continent. The Atlantic plain of the United States drew as a 30-50 km orange dune strip, the Sierra Leone coast (3 m of rain a year) as a 150 km sandy band, every small island got a tan rim. The field now carries a value everywhere: land exact, the sea a smooth pull-push average of the land around it (weighted means down a pyramid to 3 x 6, then back up), applied on the climate solve's own land mask and again after the anchor, in `export()` and `bake_rain.py` alike. The files are 35% smaller (a field without a cliff at every coast encodes cheaply) and carry less codec error on coastal land (mean 1.37 -> 0.85 levels). What reads rain over water says so: the sediment plumes had used the zero as their offshore fade, and ran murky across the whole Sunda Shelf once it was gone; they now take the shore's nearness explicitly (`landRing`, the land share of the ~31 km taps already taken). The cloud climate weights rain by land so its normalised average is not double-counted. The relief bake reads the filled field too, so the next rebuild of `_e` erodes a ~15 km coastal strip with the coast's own rain. `rerender_rain.py` is retired: it predated the anchor and would have stripped it.

**Clouds that form and dissipate** (`index__CFRAG`). Four causes behind "the clouds by Africa and the US east coast look odd":
- The renewal cross-faded two unrelated cloud fields -- half of every cycle the sky was a double exposure at half strength. A phase's life now raises and lowers its density THRESHOLD instead (young, only the cores show; mature, all of it; dying, the cores again), and the phases combine as a union. Calibrated on the observed field (a numpy replica over random pairs of its longitudes): mean opacity within 7% of before over open ocean, translucent haze (alpha 0.1-0.5) 37% -> 18% of the sky, over the subtropical deserts 34% -> 7%; rendered, global cloud brightness and cover within 4% and 3% of 3.18.
- Everything that clears a sky (dry land, the subtropical highs, a quiet synoptic spell, the lee of a range, a cold or frozen world) multiplied optical depth, and a cloud at a third of its depth is a grey veil. Most of it now raises the threshold: fewer clouds, each still a cloud.
- The eddy wind was a finite difference of the texture-filtered lattice noise over 0.03 rad; the texture unit's 8-bit sub-texel weights make that noise a staircase, and scaled by a cycle's travel neighbouring pixels drew clouds tens of km apart -- a brickwork of short dashes over the eastern US. The stream function is now analytic value noise with its exact gradient (§7.67).
- The orographic cloud and the deck sheet were carried by the whole weather clock, and a wind that varies from place to place, applied for minutes, shears anything into threads. Orographic cloud is anchored to the slope that makes it, its cells evolving in place; the deck rides the renewal clock.

**The decks are the observed decks.** The deck's placement is 3.18's (open ocean to the west, a coast upwind; the per-pixel deep-water test is gone -- it punched holes over seamounts). Its texture is now the stratocumulus the satellite field actually recorded: a fixed band 92-78 W (south of the equator, off Peru) or 137-123 W (north, off California) at the same latitude, tiled along longitude by two copies half a tile apart, each dissolving toward its own seam by the same union as the renewal phases, so no seam or mirror line is drawn (§7.72). Closed cells, rifts and pockets of open cells, at the opacity the real decks have in this shell (alpha 0.55-0.75), eroding half as deep as the weather because a deck persists. At 0 Ma the mask finds exactly the five real subtropical decks.

**Trenches that bow, bench and break** (`index__FRAG`). The section is no longer a two-sided bell: a flat floor of ponded sediment (4-24 km), a steep landward wall broken by a mid-slope terrace, a long seaward ramp to the outer rise. Along strike everything is read at a FOOT POINT 80 km up the landward wall on the pixel's normal, rotated by the plate there -- the overriding plate -- so the key is the same for the whole normal and continuous across the axis (the pixel's own plate changes at the axis). From it: festoons (a creased noise bows the axis +-30 km between sharp landward cusps, as the Aleutian, Kuril and Izu-Bonin arcs do), a +-12 km wander, ~20 km sideways steps where the trench segments, depth deepest mid-arc and saddles where a ridge is carried in. The outer wall carries its own bending-fault set -- three irregular spacings (13, 7.5, 4.2 km), segmented along strike, scarps facing the trench -- crossing the abyssal fabric, which quietens under it (§7.70). The band the distance ships in ends at 70 km behind a margin, 240 behind an arc and 110 past a line's end: the bow fades out landward, the arc stands only where a probe 215 km landward finds the band, the rise and faults finish inside the end caps, and every along-strike term goes neutral where the distance's gradient is not a distance's (§7.71). Cost within timing noise (8 interleaved repeats: 3.45 vs 3.55 ms p50 at a coastal close-up).

**Open.** The Sahel still reads as a soft ruled shoreline between sand and forest. The rain gradient behind it is gradual (the index runs 0.2 -> 0.55 over 14 -> 10 N); the palette's step from the khaki mid stop to the dark wet one compresses it into ~150 km, and finer jitter did not change it (under 1% of pixels). A fix belongs to the biome palette with `audit_biomes`, not to the jitter.

### 5.16 The shore: a baked waterline, water that has a kind, lakes that are dark (3.20)

The user, on 3.19: "can we improve our coastlines to make them look less flat and a bit more realistic ... more photorealistic. And I think we can make our lakes/freshwater more realistic in general. Let's be sure not to lose the detail and realism that we've added so far." Looked at closely (`build/verify/b0_*`, `b1_*`), the coasts were three separate things, and the lakes one.

**The waterline is a baked distance** (`build/coast_edge.py`, the green of `_w`; `shoreZ()` in `index__FRAG`; §7.73–7.75). Land or sea was the sign of the elevation field, and the Phanerozoic keyframes carry a **terrace at exactly sea level** -- code 128, +0.12 m -- along most low coasts, because the source draws its coastal lowlands at 0 m (80,895 texels at 0 Ma, 25,189 at 100 Ma, 19,231 at 300 Ma; the Carolinas' is 40–100 km wide; the generated Precambrian and the future have none). Between a texel at +0.12 m and one at −10 m the bilinear field crosses zero a hundredth of the way along, so the waterline ran through the centres of the outermost terrace texels: a polyline with the land mask's own one- and two-texel steps. 3.17's waterline warp (a noise times the regional slope, added to the height) hid the stairs by flooding the terrace wherever the noise was negative -- the torn fringe of pools and islets on every low coast. Now each keyframe ships the signed distance to a coastline smoothed over 15 km on the ground (a Gaussian of the land mask, inverted through the error function: smooth, sub-texel, exact at the contour), and the shader decides the side from it within ~10 km of that coast, the two keyframes' distances blended so the shore slides between them. Islands, straits, inlets and necks are **protected**: wherever the smoothing would lose a component, bridge a strait, cut a neck or flip a texel further than 1.3 texels from its own kind, the field falls back toward the unsmoothed mask and its magnitude is multiplied up, which closes the shader's trust band so the elevation field decides there as before (0.3–2.6% of texels a keyframe; at most 0.19% of texels change side, land area unchanged to 0.01%). Both are read at a point moved sideways by a coherent few km -- a true domain warp, larger and finer on hard steep ground, small on soft flat ground -- which bends the coast the field has and cannot open a pool. `?wline=0` is 3.17's warp; `?shdbg=1` draws the decision (red the distance, green the trust, blue land). Both latitude branches. Cost: two texture reads and nine noise taps in the coastal zone, nothing measurable (below).

**Shallow water has a kind** (`oceanColour`, `uShore.x`, `?shore=0`). The palette's last two bands took everything shallower than 90 m to a pale blue and everything shallower than 28 m most of the way to white, keyed to the pixel's own depth: terraces of flat tint on every shelf sea (the field's codes are 6–12 m apart at 30–90 m), a near-white band tens of km wide on every flat coast, and the same white off Norway, the Sahara, the Amazon and the Bahamas. They are replaced by the bottom seen through the water: two exponentials (9 m and 2.5 m scales) of a depth read half from the smoothed field, between colours set by what the water is. Warm water (sea-level temperature above ~12–22 °C) starved of river mud is clear over carbonate sand -- turquoise, pale aqua on the flats; cold or river-fed water is green and shows its floor only in the last few metres; water ringed by land (a lagoon, a sound) is dark and murky whatever the climate. At close zoom a bank is mottled with seagrass and sand at 2–5 km. The shelf's own pale blue (the tone the earlier rounds fitted to the reference) is untouched below 90 m. **Surf is a line**: the old band (−26 to −2 m, mixed to white by a noise) was most of the pale fringe; it is now drawn by distance from the waterline with the pixel's coverage of it, 220–500 m wide, broken by the swell, stronger on an open coast, absent where the sea is frozen.

**The shore is a place** (`uShore.y`, `?beach=0`; §7.76). The land colour ran unchanged to the waterline. Three things are drawn, all tone, none moving the waterline: a **strand** by distance from the waterline (280–800 m, wide on soft low coasts, thin under hard ones, absent on a steep hard coast; quartz tan, near-white carbonate where the water is warm and clear, grey shingle on cold rock), with the pixel's coverage, so it is a thread at close zoom and gone from orbit; a **tidal fringe** within a few km of the sea on low wet ground -- salt marsh, mangrove in the tropics -- reaching further up a sheltered shore than an open one and in patches; **sabkha** on a low dry coast in the heat. And the waterline is **antialiased** (`uShore.w`, `?shaa=0`): a land pixel within a pixel of it takes a share of the shallow water it borders.

**A lake is a kind of water** (`uShore.z`, `?lake=0`). Every lake was one teal ramp, brighter than the sea, with its depth as contour rings. Now: deep or clear water is near-black blue (the darkest natural surface on a continent, which is most of why a real lake reads as water); warm rain-fed water is green and loses its floor in a few metres; where evaporation outruns inflow (the app's own humidity index, and no big river running through) it is milky turquoise brine over a pale floor with a rim of salt reaching beyond the water; under high cold ground it carries rock flour; where the year's mean is well below freezing it is under ice in floes. Depth is attenuation -- an exponential with the water's clarity as its scale -- so there is a pale margin and no rings; a closed basin's lake is drawn a quarter as deep as its outline suggests. A river mouth stains the lake brown-green. The first seven metres of the lake field, drawn as land, are the lake's shore: reed and wet meadow, or salt. And the river threads (`riverPaths` in `app.js`) **stop at a lake**: a segment with both ends in open lake water is not drawn (they had crossed Superior and Victoria as pale kinked lines).

**Lakes take the era's water (3.21, 2026-11-10).** The user, on the live 3.20 at 1000 Ma: "the lakes are too dark - let's make these somewhat consistent with other bodies of water as they change color over time, accounting for size/reflection differences." 3.20 drew deep lakes at their true-colour value, near black, beside a sea this app draws as a bright bathymetric blue whose hue changes with the era (§7.80): on Rodinia a black lake sat next to a teal ocean. The lake's base is now the sea's own hue and shallow colour for the age (the two `uSeaTint` mixes `oceanColour` makes), a little greener and less blue for fresh water, and the deep tone scales with SIZE -- the share of two rings (~45 and ~90 km, eight taps of the lake field) that is lake: a pond reads about 0.7 of an inland sea's tone, for its smoother surface and shorter water path. The kinds (productive green, brine, rock flour, ice), the attenuation margin, the salt rim and the inflow stain are kept as departures from that base; the productive shift is small, because taking the blue out of an already green Proterozoic hue made a bottle-green lake. Checked at 1000 Ma, 300 Ma, 0 Ma (Great Lakes, the Rift, Tibet, the Great Basin, the Canadian north) and +100 Myr, each with the sea in frame.

**Measured.** Frame time at 2560×1440, four interleaved repeats, old against new: Aegean 10.2 vs 9.9 ms p50, Great Lakes 10.0 vs 9.8, the Carolinas 9.6 vs 9.0 -- inside the harness's noise (§7.64). Both sheet sets re-baked and the preview rebuilt; `FIELD_V`, `SHEET_V`, `IMAGERY_V` bumped.

**Open.** (Fjords and rias were open here; 3.22 draws them, §5.17.) The protected features (capes with inlets, island groups, straits) keep the field's own stairs. The present-day lakes' depth is a distance from their shore, not bathymetry, so the pale margin is the same width in Superior and in Erie. The river threads are GL lines and do not rasterize headless (§7.16): the lake cut-off was checked in the data, not in a picture. The Sahel's ruled edge and the straight-sided biome steps of some deep-time interiors (100 Ma North America) are the palette's khaki-to-forest step, as recorded in §5.15: seen again this round, not touched.

### 5.17 Drowned valleys: fjords and rias (3.22)

The user: "let's do the fjords and drowned river valleys". A rugged coast was the smoothed coast bent by a few km, so Norway, British Columbia and Patagonia were clean curves at every zoom. A fjord is 2–6 km wide on a ~10–20 km grid, so it has to be drawn per pixel; §5.16 expected that to mean letting the erosion relief cut below sea level, which lakes, marsh and the biomes all lean on it never doing. It does not: the water is drawn over finished ground, as a lake is, and no elevation, coast distance or climate value changes.

**Where: a baked guide** (`build/drown_guide.py`, the alpha of `_w`; RGB untouched). `F = G · (1 − d/90 km)`: d the ground distance to a sea of more than 250,000 km², G how much relief stands behind that stretch of shore (land smoothed at ~25 km, its maximum within ~55 km: 0 under 70 m, 1 over 480 m). G is read at the shore a point drains to, so F only falls inland and a valley cannot be cut off from the sea (§7.81). Its value is how much further a flooded valley may run, its gradient is the way the valleys drain.

**What: a valley network with a sea level in it** (`drownedKm()` in `index__FRAG`, until 3.53; since then the carved valleys themselves, §5.51). Trunks are one stripe octave of the erosion filter (44 km apart) running down the guide, each flooded to its own head; arms leave them at an acute angle on both sides; on a glaciated coast a second family runs along the shore behind the outermost land, the sounds that make an inside passage. All of it is in the material coordinate, so an inlet rides its crust and holds still through playback. Walls are shaded for a few km either side; water takes the era's sea hue, as lakes do; the coldest inlets carry ice.

**Which kind** is the climate's: fjords where the sea-level temperature is under ~7–12 °C in an age with ice sheets (`uDrown.z`, from the timeline's `iceT`), fading out under a standing ice sheet, where the trough is full of ice; rias elsewhere on hilly, rain-fed coasts, half as strong in an ice-free age, because it is the rise after a glacial that floods river mouths. Seen: today's Norway, Greenland's south, British Columbia, Patagonia; the Gondwanan margin at 300 Ma, Ordovician Gondwana's ice edge at 440 Ma; none on the same latitudes at 90 Ma.

**Checked.** At globe zoom the picture is the same to the noise of a repeat shot (0.003% of pixels), so the sheets were not re-baked (the effect is gone by 7 km a pixel; a sheet texel is 9.8 km). Labrador at 90 Ma: 0.02% of pixels change with it off. 4, 2.5 and 1 Ma and 303, 302 and 301 Ma: the same inlets in the same places. Frame cost over Norway at the closest zoom +0.7 to 2% on a software renderer; a real GPU was not timed. `_w` grows from 39 to 52 MB over 252 files. Knobs: `?fjord= ?ria=` (0 off) and `?drdbg=1` guide, `2` gates, `3` water.

**Open.** The inlets are generated: Sognefjord is not where the atlas has it, and the Chesapeake, on a flat coast, is only what the grid resolves. No bathymetry goes with them, so an inlet reads as dry ground to a click. Fjord lakes inland of the head are not drawn.

### 5.18 The photoreal round: light, air, ground, sea, ice and rest (3.23)

The user, on the review of the planet across its timeline: "I like all of the recommended improvements - let's implement all of them". Eight items and the accuracy list, in one round.

**One sun, one air** (`web/shaders/_air.glsl`, spliced where a source carries `/*@air*/`). The terrain, the sheets, the preview, the clouds and the ambient page each had their own idea of a terminator and a limb. They now share one: a sun fixed to the camera's upper right (`SUN_V`), light that falls off toward the far edge, air that thickens and whitens toward the limb and warms at the terminator, a sun reflection on water only. The halo (`HVERT/HFRAG`) is a function of how close a ray passes to the ground. `uAir` carries the era: haze, day falloff, glint, and a dun tint before 540 Ma (illustrative).

**Vegetation is a cover, not a stop** (`coverAt()`). Forest, woodland, savanna, grass and scrub, desert follow from rain over evaporation and warmth, fitted to 60 places of the present. Before grasses (`uGrass`) the open classes are fern and shrub, greener and greyer, with no savanna gold.

**Bare continents have geology** (the `bareG` block): domed granite, greenstone, dykes close up, rusty sandstone basins, flood basalt, braidplains. Where each body sits is a noise of the crust's own coordinate, not a map.

**The sea.** Hue moved off violet at the same brightness; carbonate platforms and a reef line at the shelf break by age (`EPOCH_BANK`, `EPOCH_REEF`, in `uEpoch.y/.z`), on warm shelves away from river mouths, none for ten million years after a great extinction; plumes gathered at mouths; the abyssal-hill fabric at 0.62 from 1.55 with its floors raised.

**Snowball.** Bare blue glacier ice in the tropics, drawn out along the meridians, with dust bands; snow poleward of ~20 degrees; dry valleys on tropical land; no shore, because the ice runs over it.

**Mountains.** The ranges before ~70 Ma and after +70 Myr are relief.py's, and their finest band is rows of gullies one texel apart. Shaded like a survey they were a maze. `uHsK`, `uShadeK` and `uEroK` ease between 60 and 160 Myr from the present: that band is mostly handed to the shader's own erosion relief. A valley floor on broken ground is no longer painted as water (§7.85).

**Ruled lines** had two causes. The rainfall solve carries moisture along rows and columns, so its dry shadows were boxes and the forests copied them (58 E at 20 Ma, a strip south of every highland at 320 Ma): `rain_soften.py` reads land rain through a gentle wander and a 130 km mean, off high relief, for every age but the present. And the crust's texture coordinate jumps at a plate boundary: `build_seams.py` writes the neighbour's slot and the distance to the seam into G and B of `_p`, and `seamFbm/seamNoise` read coarse tones in both frames and mix them there.

**Tibet at 20 Ma** was a solid ice cap. Two causes: the ice-sheet test asked only whether the ground was cold, which altitude alone answers (a sheet now needs a cold sea level too), and the source grid puts the whole young plateau at 6 to 8 km, which no crust holds (the massif's excess over 5 km is taken off before the snowline is asked).

**The first clouds wait for their picture.** Until the cloud image arrived the deck was drawn from its broad bodies alone, smooth white slabs over the opening view. The first fade now starts when the image is in, or when it is known not to be coming.

**Sharpen at rest** (`refineWanted()`, in the ground cache). A wide view draws from sheets whose texel is 9.8 km. 450 ms after the view stops, the live shader redraws the cached ground in 32 strips, and then nothing is drawn until something moves. `?refine=0` turns it off.

**Checked.** Looked at: 0, 20, 100, 300, 320, 420, 450, 700, 850, 1000 Ma, +150, +250. Both sheet sets and the preview re-baked. Made in a cloud session: no real GPU was timed, and the checks that need `data/` or Google Chrome did not run (HANDOFF).

### 5.19 Every name on its own ground (3.24)

The user: "let's review and ensure that our labels are accurate and accurately placed throughout our timeline. E.g., at 199 Ma, the "Navajo Erg" (desert) is in the middle of the ocean; around the start of the cryogenian, Rodinia's label moves southward and floats before disappearing."

**One place decides where a name stands.** The build tracked a name on its plate, then `snapLabel` in the app moved it again as it was drawn, looking for a patch of the right medium within 14 degrees (tracked) or 90 (untracked). It moved 174 of 340 names by more than two degrees at some age, and no audit could see it. `labelPos()` now draws the baked track and nothing else; `build/label_place.py` is the last word in the build. A name is *crust* (a present-day coordinate riding its plate), a *gap* (the middle of two or more margins), a *ridge* (the nearest drawn axis to the middle of its margins) or *given* (oceans, seeded plateaus, composites). `settle()` then chooses small steps onto the right medium for the whole life of the name at once, by dynamic programming, so it does not twitch.

**Coordinates in `features.LABELS` are present-day ones.** Twenty-four were written where the thing stood in its own era, had no track, and leaned on the 90-degree search: the Navajo and Coconino ergs, the coal forests, the Karoo ice, most Precambrian names. All are now the real place (the Navajo Erg is in Utah).

**Precambrian names ride cratons.** Each block of the generated world is a cut of present-day crust with a pose in `web/platerot.json`, so a present-day coordinate has a Precambrian position (`build/crust_frame.py`). Rodinia rides Laurentia at the Grenville front; it was the middle of the largest landmass, which hopped as the continent broke up. Pannotia rides Amazonia, for the same reason. Pangaea Proxima stays beside Africa.

**Facts corrected with it.** Windows: Navajo Erg 185-201 (carbonate dates of 200.5 and 195.0 Ma, Parrish et al. 2019), Karoo ice to 282 (Griffis et al. 2025), Avalon realm 560-575 (Matthews et al. 2020), Mozambique Ocean to 620, Adamastor Ocean 555-735, Rheic Ocean to 345, Damara Belt 500-545, Argoland 145-165, Anatolide-Tauride Block from 50 (the map draws no ground for it before), Laurentia, Baltica and Siberia back to 700. Duplicate entries for North China, South China and the Kalahari Craton merged. Cards rewritten where they disagreed.

**Where the map has no water.** The elevation model leaves the Eromanga, Bitter Springs, most of the Trans-Saharan, the late Turgai and West Siberian seas and the last of the Nama dry. The name stays on its own crust and the card says so. (Flooded in 3.25, §5.20.)

**Without `data/`.** `label_tracks_ref.json` holds the pyGPlates tracks of the catalogued points, and `crust_frame` reads the rest from the shipped `_p` fields and `platerot.json`, so `build_labels()` runs in a cloud session. The future half of the tracks is kept from the shipped file there, because it needs the MORVEL file.

**Checked** by `audit_label_home.py`: carry each drawn position back to the present on the plate under it, and compare with the coordinate. 0 findings; every contact map from +210 Myr to 1000 Ma was read by eye.

### 5.20 The lost inland seas (3.25)

The user, asked whether to flood the six basins §5.19 had found dry: "let's merge and fix the basins."

**Why they were dry.** `epeiric.carve()` blends the ground toward a shallow depth under round falloffs, and a blend cannot wet ground much higher than the sea is deep: at +250 m a 110 m sea needs a weight above 0.69. The Trans-Saharan was authored and came out as three ponds. The other five were never authored, and the Precambrian grids never went through `carve()`.

**What replaces it** (`build/inland_seas.py`). A sea is an outline in present-day coordinates, the extent of its marine beds, carried back on its own crust by `crust_frame`. Inside it the regional height is taken out and a shallow floor put in, and the relief that is left stays, damped, as shoals and islands. The shore wanders on noise fixed to the crust, so it is the same shore from keyframe to keyframe. Where a plate boundary cuts the outline the shore stands off the seam. Each sea has a curve of depth and of how far its shore stands outside the outline. It lowers ground and never raises it. Sources are in the module's header.

| sea | wet keyframes | at its widest |
|---|---|---|
| Eromanga | 100-125 Ma | 1.6 million km² |
| Trans-Saharan (Gao, Iullemmeden, the Bornu and Bida arms) | 50-100 Ma | 70 and 95 Ma, round the Hoggar |
| West Siberian | 35-100 Ma; its Arctic gate 50-95 | with Turgai, over 3 million km² |
| Turgai, with the Turan plain | 35-95 Ma | |
| Bitter Springs | 780-810 Ma | 1.6 million km² |
| Nama | 540-555 Ma | 0.8 million km² at 540 |

**The rain follows.** The climate solve is run on the ground before and after, and only the difference, smoothed, is added to the shipped `_r`, so the anchoring and softening already in it stand. The coasts of the new seas are wetter and greener. Then drainage, lakes, coast distance and foreland (`rederive_fields.py --ages`), and `inland_seas.py --settle` puts the shipped `_d`, `_w` and `_f` back everywhere more than six degrees from new water: re-encoding `_e` moves codes by one all over the world, which is enough to flip a pond on the far side of it.

**Windows.** The Turgai Strait is 97-33 Ma, from 160-29: before the late Cenomanian the name had been standing on a different sea by the Caspian. Eromanga 125-97, West Siberian 100-34. `audit_label_home`'s DRY list is empty.

**Two liberties.** The Bitter Springs Sea drained through the Adelaide Rift; this plate model has a continent against that side of Australia, so its mouth is on the ocean the model does have. At 540 Ma the map has mountains over southern Namibia, and the Nama is cut into them, with its mouth across the Rio de la Plata side.

### 5.21 Cimmeria's own ground (3.26)

The user, with a picture of 200 Ma: "Cimmeria (attached) looks artificially smooth - can we improve this while remaining accurate to our model?"

**Why it was smooth.** The source has no terrain there at some keyframes. At 240 and 200 Ma it draws a flat lens with a shelf of constant width; at 225-205 Ma the west is a plain at sea level cut along a straight plate seam, beside a shelf that is dry at one keyframe and wet at the next. At 195 and 190 Ma it does draw the ribbon: highs along both margins, a shallow sea between them, islands in the west.

**What replaces it** (`build/cimmeria.py`). One landscape for 245-180 Ma, fixed to the crust: seven highs and four basins as spines in the ribbon's own coordinates, and noise of the same position. The two tables HIGHS and DRY hold what changes with age: how high each belt stands, and how much of the ribbon is dry. So a bay at 215 Ma is the same bay at 200. The shelf edge, the plates and the ranges the source drew are kept; those ranges get valleys. From 185 Ma the source joins the interior to Asia as a dry plain, and it stays dry and gets low hills. At 225 and 220 Ma the plain from Sibumasu to Indochina, at exactly sea level in the source, becomes low ground.

**The frame.** The plate raster gives the ribbon one slot, but the source's outline does not ride that plate exactly: it slides 5-10 degrees over the interval. `FIT` holds a small extra turn per keyframe, found by laying each shelf (and the northern arc) over 210 Ma's.

**What it rests on.** Middle Triassic carbonate platforms, mostly under water. A gap in the record across Iran in the late Carnian and early Norian, put down to Cimmerian uplift: the driest interval, 60% at 220 Ma. Shemshak deltas and shallow sea after it, with the Gorgan high staying land. Southern Qiangtang shallow marine, northern and central Qiangtang land in the Early Jurassic. The papers are in the module's header. The pattern and its timing come from them and from the source's own drawn keyframes; **the exact shape of each island and bay is generated.**

**Order.** `epeiric.carve()` calls it after `inland_seas`, so a rebuild from `data/` has it before `relief.py`, which smooths hills of 350-800 m a little. The shipped fields were edited after relief. `cimmeria.py`, `rederive_fields.py --ages`, `cimmeria.py --settle OLD_FIELDS`, labels, sheets.

**The Kunlun.** Its anchor (90, 36) rode the Cimmerian plate, which put the name on an island across Palaeo-Tethys from Asia. At (88, 37) it rides the Tarim edge, which is what it was.

### 5.22 Ground where the source has none (3.27)

The user: "let's fix the northern Gondwanan coast - let's also review and address any other similar issues across all lands and across the timeline."

**The review.** Every keyframe was scanned for ground with no detail finer than about 150 km (`ground.fine`), and every keyframe was compared with its two neighbours carried on the model's plates, to find coasts that only one keyframe has. Four kinds turned up:

| ages | what the source drew |
|---|---|
| 240 Ma | one shelf of constant width round all of Pangaea, and a plain at +10 to +60 m where 245 and 235 Ma have shallow sea: northern Gondwana, Arctic Siberia, western and northern Laurentia, Indochina, eastern Australia. 205 and 200 Ma have a piece of it round the Arctic, 180 Ma along Arabia and India |
| 540-285 Ma | coasts and shelf edges as smooth curves, shelves a table at exactly -200 m, lowlands a table at one height: up to 12% of the land and 40% of the shelf at 440 Ma |
| 1000-545 Ma | cratons with rounded outlines and an even shelf |
| 280-150 Ma | flat patches on maps that are otherwise drawn |

Younger than 150 Ma nothing needed it. The coasts one keyframe has alone there (75, 70, 40 Ma) are real seaways opening and closing, and what is flat (Tibet's plateau, the West Siberian sea) is flat in the world.

**The fix** (`build/ground.py`), in three steps. *Borrow*: at the four placeholder keyframes the margin's ground is the neighbours', carried on the plates; the keyframe's own ranges stay. At 240 Ma, whose whole margin is borrowed, the waterline is then moved a cell or two either way, because two carried coasts averaged are smoother than either. *Warp*: elevations are read through a displacement of some tens of km, so coast, shelf edge and foothill wander and no land or sea is added; the shelf edge has a second displacement of its own, so its width varies. *Relief*: swells of tens of metres on featureless land; banks, basins and some low islands on featureless shelves.

All of the noise is a function of the crust's present-day position, so a bay at 480 Ma is the same bay at 475. **The large shapes are the source's. The bays, banks and islets are generated**: no published map resolves a Cambrian coast to 50 km.

**A shelf basin is not a shelf break.** The new basins sit at 190-235 m on shelves that lie at 170, and `shelf_edge.py` drew the continent's edge round each one: hundreds of ruled pools on the epeiric seas up close. It now takes a hollow that never passes -330 m as part of its shelf. Shipped for 260-540 Ma, where it matters; a rebuild applies it everywhere.

**Not touched.** Cimmeria's window while `cimmeria.py` has it; ranges above about 900 m, whose fold and thrust fields are laid on them; the open ocean.

**Order.** It edits the shipped fields and runs LAST, after relief: its test for "no detail" would take ground that is waiting for its relief for a placeholder. `epeiric.carve()` does not call it. `ground.py`, `rederive_fields.py --ages`, labels, life cards, sheets, preview. `web/ground.json` remembers what is done; `ground.py --check` says what a rebuild has undone. The marks `inland_seas.py` and `cimmeria.py` keep of the files they wrote move along with it, so neither runs a second time on top.

### 5.23 Ice, shallow water, sun and cloud (3.28)

The user, of the second planet review: "great. let's implement all these changes, in your proposed order." This is its items 1 to 3 and its accuracy list. Items 4 to 8 follow.

**Ice has a map** (`build/ice_field.py`, the new `_i` field). The margin was a temperature test, and temperature is a function of latitude, so every sheet and every pack ended on a parallel (0.6 to 2.2 degrees of wander at any age). Each keyframe now carries two signed fields, land and sea, in "degrees past freezing" with the edge at zero. On land: height, distance inland and cold, plus the ice centres the record names, each at its present-day address and carried by the plates (`CENTRES`: Gamburtsev, the Paraná, the Congo, Hoggar and so on), plus crust-fixed lobes. At sea: cold, the boundary currents, enclosure, noise. Both are shifted by one number until the area is the record's (`LAND_ICE`, `SEA_ICE`). Today's land ice is the surveyed outline (Natural Earth, public domain, `present_ice.json`; redone in 3.38, §5.33). A snowball keeps the thermal test. **The areas are the claim; the outlines before today are reconstructions in the style of real sheets.**

The shader draws dry snow, blue ice, melt ponds and a dirty ablation belt on land with till in front of it, and pack ice as tongues and floes with leads. Ice colours stay under about 0.84, because the live daylight pass brightens them (trap 7.98).

**Shallow seas have a floor** you can see through the water: sand, weed and silt by depth and distance from shore, attenuated by the water's clarity. Strength follows the era (`uEpoch.z`).

**The sun's reflection** is a rough one: narrow where the sea is calm, broad and broken where a wind noise says it is not, with nothing on ice. **Clouds** have relief from their own thickness and cast a displaced shadow.

**Accuracy.** After each Snowball the table no longer keeps ice: a super-greenhouse after the Sturtian (660-655 Ma), a shorter and milder one after the Marinoan (635-628 Ma). Qattara, the Danakil, Turfan, the Chotts and Death Valley are dry (`dry_basins.py`: the `_w` dry flag, read for today alone through `uDry` 2 and 3). Tibet from 40 to 15 Ma was a table at 7300-8000 m in the source; `tibet.py` draws a 4 to 5 km plateau with ranges and a front (published heights, generated relief). Facets of the sea floor turned from the sun no longer clip to half tone.

**Order.** `tibet.py` after any rebuild of an `_e` there, then `rederive_fields.py --ages 15,20,25,30,35,40`; `dry_basins.py` after anything that writes `phan_0000_w`; `ice_field.py` after the climate table, an `_e` or the plate fields change, then `refresh_manifest.py`. `ice_audit.py` reads the maps.

### 5.24 Rivers, clouds by climate, a sharp close view, an older sea floor, polar forests, a future that moves (3.29)

Items 4 to 8 of the second planet review ("in your proposed order").

**Rivers are lines with a width** (`build/river_field.py`, the alpha of `_d`). The drainage raster drawn directly gave threads a pixel wide and lost the Indus. Each keyframe's ground is now filled from the sea inward and its runoff (rain less Budyko evaporation) routed to a discharge; cells above 12 km3 a year become lines in four sizes, with a delta where a big one meets low ground. One byte a texel: `63*size + distance to the nearest line`, 0.45 km a step. The shader solves each cell's four corners for the side of the line they lie on (`rivAt`), and the corner codes are FITTED by coordinate descent so that this solve gives the lines back (a missed line at 0 Ma: 2% of the length, from 10 to 15%). Today is surveyed (Natural Earth, public domain, `present_rivers.json`). Drawn: water by its silt (brown from high wet ground, dark from the north, green in a desert), a wet belt that widens on a delta plain, and valleys cut where a river crosses a range. Rivers and their mouths before today are the model's. The old thread overlay in `app.js` is gone.

**Clouds follow the climate** (`CFRAG`). Storm belts and the dry highs shift poleward in a warm world and equatorward in a cold one (`bandLat`), stratocumulus decks break up in a hothouse (Schneider et al. 2019), a snowball has thin flat zonal cloud, warm open seas can hold a few cyclones (their look is §5.25).

**The close tile** of 3.29 is replaced by the ground pyramid (§5.27).

**The sea floor, 1000 to 180 Ma** (`build/old_floor.py`). Almost no crust of that age survives, and the invented floor looked it: blurred rectangles, equal round seamounts, islands like beads. The regional depth stays; swells, plateaus, volcano provinces, bent hotspot trails and a scatter with power-law heights are drawn at addresses in the crust's own frame, so they ride their plates.

**The map's seams** (`build/map_seams.py`). A grid in longitude and latitude has two places where a source can fail unseen: the date line, where the two edges of an `_e` differed by up to kilometres and drew a straight cliff, and the poles, where ridges met like a pinwheel (100 Ma was the worst). The step at the date line is shared by both sides over a few hundred km; the ground at a pole with a pinwheel is rebuilt from its ring; at 85 to 125 Ma the coast that the source ends on a ruled meridian is bent. Every past and future keyframe has been through it, today's has not.

**Flat drowned plates** (`build/flat_plates.py`). At 26 keyframes a block of drowned margin stood at one depth to the metre (1.3 million km2 at -847 m north of Laurentia at 245 Ma; whole margins at 545 and 550 Ma, where two reconstructions are blended), and the shader drew it as a pale sheet with a ruled edge. The depth there is now a harmonic fill between the shelf on one side and the deep on the other, with crust-fixed relief on it.

**Rain for the warm poles** (`build/warm_rain.py`). The rain solve hands moisture outward from the equator and leaves the poles dry whatever the climate: 100 mm a year at 80 S at 90 Ma, where Klages et al. (2020) find about 1,120 mm and a temperate rainforest. Polar land is raised toward a wet coast and a drier interior as the globe warms from 18 to 27 C. The future's middle latitudes gain about a third.

**The future moves** (`build/future_ground.py`). Coasts and lowlands wander by tens of km, fixed to the crust and growing with time; mantle swells of up to some 300 m come and go; hollows in wet country silt up; the open ocean gets `old_floor`'s floor where the source had none. `veg` in `climate.py` falls less, because CO2 stays above today's in that table and starves nothing; and the shader now thins the cover where it is dry, where it used to lay three fifths of bare rock over the wettest forest too. All of it is invented within what the process allows.

**Canyons on the continental slope** lost most of their shadow in the shader. Cut off by the prominence gate, the darkest strokes stood alone in the open Mediterranean and round every bank of the Cretaceous as black dashes.

**Order.** `warm_rain.py` after `rain_soften.py`; `map_seams.py` after `ground.py`; `old_floor.py` after `map_seams.py`, `flat_plates.py` after both; `future_ground.py` last on the future's keyframes, after `rebuild_future.py`; each edits the shipped fields once (a second run is a no-op, two at the same time are not: trap 7.99); `rederive_fields.py`; `river_field.py`, which must follow anything that writes `_d`; `ice_field.py`; manifest, labels, sheets, preview.

### 5.25 Storms that were real (3.30, 2026-12-30)

The cyclones of 3.29 were a formula, two smooth arms and a round eye at three sizes, and read as one stamp. Now every storm is cut from a satellite scan. `build/storm_atlas.py` reads sixteen tropical cyclones from NOAA's public GOES archive (`--fetch`, range requests, about 10 s a storm, crops kept in `build/cache/storms`), lays each north up on a plane centred on its eye and writes `web/imagery/storms.webp` (4 x 4 cells of 512; R cover from the 0.86 um band, G cloud-top height from 10.3 um) with `storms.json` (name, scan, true width, hash). They were picked to differ: compact Dorian, giant Epsilon, Kirk with its tail, sheared Paulette, Kevin falling apart, Rina before it had a shape.

`storms()` in `CFRAG` keeps up to five alive over the era's deep water. Each takes its own cell (ids alive together never share one), heading, size, stretch and bend, is mirrored south of the equator, turns faster at its heart than at its rim, forms from its thickest cloud and comes apart from the edges in. Inside its outline the storm replaces the borrowed weather. It fades in after `loadStorms()` lands; without the atlas there are no storms. `APP.weather().storms` reports the cells loaded.

### 5.26 Ground cut by water (3.31, 2026-12-30)

The maps hold height every 10 km. Up to 3.30 the shader filled the gap with drawn gullies (`eroRelief`, §5.10), which read as comb strokes from close up, and the rivers were lines laid over them. Now, when a close view settles, the ground in it is carved by running water and the terrain shader draws from the result.

**The carving** is `web/carve.js`: stream power (water times slope lowers a cell), silt in the hollows, creep on the slopes, and a push back toward the height the map gives. It runs on a fixed lattice of tiles in three sizes, 4.9, 2.4 and 1.2 km a cell; a child starts from the ground its parent cut and takes in the water its parent sends, so a valley is the same at every distance and in every view. The file is three things at once: the worker, the page's tile arithmetic and a node module. `node build/carve_test.js` checks it (repeatable, rivers do not climb, water gathers).

**Its inputs** come from the terrain shader itself (`uCarveIn` 1 and 2, `carveInputs()`): height over the water, hardness, rain, lake depth, distance to a mapped river and its size, the relief there is to cut, noise fixed to the crust. So every age uses its own map, rock and climate, and nothing new ships.

**Mapped rivers keep their course.** Their cells are a trough in the routing, at the coarsest size from the map and below that from the parent, and carry at least what they are known to carry (`known`; `carries()` turns the map's size of 0 to 3 into water, and keeps even size 0 above the 2 `RIV` a child tile needs to inherit it), also where a river leaves a tile and comes back. The shader's test for a mapped river (`mq`) starts at the same number, so change both together.

**The result** is three stacked planes a tile: slope and height change; nearest river, its water, height above it; the cell's own water, height against its surroundings, full slope. A fourth plane holds the satellite ground (§5.27). They ride on the atlas's texture unit, swapped in by `_pyrDraw()` for one draw and out again, because the shader is at 16 samplers. `carveAt()` reads them.

**Dry mountains are cut as deep as wet ones.** The water falls off with the rain, the cutting much more slowly (`K`, with `rw`): the rain is rare there, and nothing holds the slope when it comes.

**What is drawn from it:** the light and height (the drawn gullies step back by `1-gCv`), rivers where the water runs, floodplains as wide as the low ground beside them, side valleys (darker and greener in the wet, pale washes in the dry), rock on steep faces. Under a dry sky only a mapped river runs all year; the rest are dry beds. Before land plants a floodplain is bare sand.

**Switches.** `?carve=0` turns it off; `?cvN= ?cvH= ?cvF= ?cvS=` scale light, height, floodplains and side valleys. When tiles are cut and how they reach the screen is §5.27.

### 5.27 The ground pyramid, and real ground (3.32, 2026-12-30)

**Why.** Up to 3.31 a close view was made for one camera and thrown away. The carved tiles and the close tile were kept under a key that held the height exaggeration, which changes with the zoom, so every wheel step emptied both; nothing was cut or drawn while the globe moved; and each stop began a wait of 5 to 10 s, with the coarse world sheets showing until it was over.

**The pyramid** (`app.js`, "THE GROUND PYRAMID"). Close ground is kept as finished pictures on the carving's lattice, three levels. Each tile is cut once (its inputs are read back through a fence, so nothing waits on the graphics card), drawn once by the terrain shader and kept in the card's memory, up to 480 MB on a large machine and 170 MB on a small one. Its key (`pyrKey`) holds what the ground is and nothing about the camera. Keep it that way: trap 7.104.

**The window.** What the globe shows below 12 km a pixel is one flat texture of the ground in view, seen from straight above its middle (an orthographic plane, so the poles and the date line are ordinary places). `pyrWindow()` lays the world sheets into it (`uWinDraw`), then every finished tile, coarse under fine, each fading in over a third of a second. It is laid again when the view nears its edge or the zoom outgrows it. `LFRAG` reads it moving and still alike, so there is no change of picture at a stop. The live terrain shader draws the globe only during playback close in, and holds the picture after a pause until the pyramid covers the view (`_pyr.hold`).

**The work** (`pumpPyramid`) goes on every frame, also in a drag: coarse levels first, nearest the middle first, then a margin and the next level down once the view rests. `_pyr.px`, the pixels it may draw in a frame, follows the frame rate. Up to 14 workers. Every tile is drawn into a float target and copied, because each kind of target makes the card build the terrain shader again (1 to 2 s).

**The view glides** (`glide`): a wheel step eases to its height and a globe let go while turning runs on a moment, unless the system asks for reduced motion.

**Real ground.** `build/ground_atlas.py --fetch` reads thirty-six places of 256 km from the ESA WorldCover Sentinel-2 composite (2021, CC BY 4.0) into `build/cache/ground`, and the default run evens them and writes `web/imagery/ground.webp` (6 x 6 cells of 384) with `ground.json`. Rows: sand, hot rock, rugged dry land, cold dry land, red semi-arid land, plants. `GRFRAG` strews points about 90 km apart over the crust, each laying a piece picked by climate, cover, sand and ruggedness, and writes the ratio to that ground's mean colour into the fourth plane; `FRAG` multiplies it in and draws the whole palette toward the satellite's mean (`groundMean`, whose numbers must match in both shaders and the atlas's `GM`). `?ground=0` turns it off; `?grB= ?grP= ?grD=` scale it on bare ground, on plants, and the detail.

**Light.** Ridges cast shadows on the carved ground (six taps toward the sun, `carveH`), and low land lies under a thin haze.

`?tile=0` goes back to the live shader at every rest. `APP.pyramid()` reports: `fine` is the share of the view covered at the wanted level, `any` at any level.

### 5.28 The timeline in motion, and coasts, snowballs, deserts and the sea floor (3.33, 2026-12-30)

**Why.** Close ground belongs to one age, so the moment the age changed it was thrown away and came back seconds after time stood still. A drag, whose ages go by faster than their pictures load, was drawn from thumbnails 256 texels wide. And the world sheets still wore the look of 3.29.

**In motion** (`app.js`, "THE TIMELINE IN MOTION"). While the age changes the sheet material draws the globe (`timeMoving()`), from three things:

- *The world sheets*, where the pair's are here.
- *The small sheets*, `sheets1024/`, the same pictures a quarter as wide (`build/build_minis.py`, about 60 KB each). Fetched in the background from 1.5 s after the opening, nearest age first; a small machine or one that asks to save data keeps to the 20 ages either side. `choosePicture()` takes the pair's own pictures, or the nearest one held within three keyframes. A full sheet takes over from its small one in a quarter of a second.
- *The carried ground.* `ageStep()` runs before anything of a new age is bound. It draws the last finished close view less the world sheet under it into a texture (`uWinDraw` 2), and `LFRAG` adds that difference back where its plates have taken it. A plate's slot number means nothing from one keyframe to the next, so `web/platetrack.json` (`build/build_platetracks.py`) says which slot each one was; `_crustTurn()` follows the chain and turns the crust with `platerot.json`. It counts in full for 6 Myr, falls to 0.6 by 45 and is gone by 600; land that has turned to sea takes none. The slot raster of an age a drag passes over comes from `web/slots.bin` (`build/build_slotpack.py`, all 251 at 512 x 256 in 666 KB).

In playback `pumpRoll()` cuts and draws the ground for a keyframe the clock has yet to reach, a few tiles a frame, and it takes over from the last in 1.4 s. The clouds stay up in a fast drag, at under half strength while the land under them is another age's.

`APP.motion()` reports the picture in use, the weights and what is held. `?carry=0`, `?roll=0`, `?nominis` turn the parts off; `?minibase=` and `?slotbase=` read them from elsewhere, as `?fieldbase=` does the fields.

**Every look change needs a sheet bake.** Whatever moves is drawn from the shipped sheets, so a change to `FRAG` without a bake shows the old world each time the slider moves: trap 7.106.

**Today's coast is the survey** (`build/present_coast.py`): Natural Earth's 1:10m land, minor islands and 200 m line, for `_e` and G and B of `_w` at 0 Ma. The present-day source map had 114,000 cells of shallow sea as dry ground.

**Older coasts** wander by 60 km, 25 and 9 with the crust, ragged on some stretches and plain on others (`shoreZ`, faded in from 1.5 to 6 Ma). Small shallow hollows below zero with no way out are no longer sea (`coast_edge.py`, `_pools`). The shelf edge is crisp on a real slope and soft where the floor only sinks (`shelf_edge.py`, `gShelfS`).

**Land.** Rock, plain and dune tones are keyed to a relief measure whose threshold wanders with the crust (`rugT`), sand seas have dune fields and smooth sheet, forests have bays and tongues, dykes run in swarms. Snowball dry valleys have rock of their own. **Sea floor.** Long low swells lead and the abyssal hills are a fine tooth on them; knolls are round and of many sizes.

### 5.29 Closer in (3.34, 2026-12-31)

**Why.** The last of the nine approved steps toward Google Earth's detail: the camera stopped at zoom 1.35, about 2,000 km up. It now goes to 1.16 (`ZOOM_IN`), about 1,000 km.

- *A fourth size of carved ground.* `carve.js` has `LEVELS=4`, a cell of 0.61 km, and the pyramid `PYR_TOP=4`. It is cut from its parent like the others. The playback's rolled view stays at three.
- *Real ground blends* (`GRFRAG`). Which piece of ground a place wears was a hard choice per pixel from 10 km fields, which showed as flat patches with square corners. The line is now ragged, and one kind thins into the next.
- *Cloud up close* (`CFRAG`, `cloudFine`). The observed sky has a point every 10 km. Between them the edge of a cloud is worn into heaps from 27 km down to 2, each size only when a pixel can hold it, and riding the piece of sky it belongs to. Off above 4.5 km a pixel. `?cfine=0` turns it off.
- *The sea floor.* The trench distance is read through a quadratic spline (`trTapS`), because four texels gave a flat facet per 39 km cell and every fold turned a corner there. A shelf's edge is at least 9 km wide. Its outer part takes the blue of the slope beside it.
- *Lake margins* are patches of meadow and mud.

The shelf colour and the lake margins change only below 2.4 km a pixel, so the world sheets of 3.33 still match and were not baked again.

### 5.30 Mountains to scale, and storms sized by their climate (3.35, 2026-12-31)

**Why.** August found the mountains out of proportion up close, worst on narrow land. Measured against Copernicus heights of six ranges (`build/carve_scale.py`), ridges 10 to 40 km apart were up to 1.7 times too steep and ridges 1 to 5 km apart held a quarter to two thirds of the real slope. Real ground is steepest at its smallest ridges; ours was steepest at its largest.

- *The carving* (`carve.js`, table `P`, one column a level). Refitted until the slope in every octave from 1.2 to 78 km stands near the real one. How much relief a place may have comes from its height and the spread of heights within 12 km (`reliefOf`, fitted to the six ranges, correlation 0.84), so a coastal plain stays flat beside a range. It starts from the map blurred by 3.4 km, which takes the 10 km grid's creases out, routes water over ground roughened at a scale of its own, and saws rivers downhill at the end.
- *The picture of it* (`FRAG`). The carved slope is now the whole slope, and the broad hillshade fades out under it close in. Carved ridges, hillshade and cast shadows had been lit from three directions; all take the hillshade's.
- *Drowned valleys* on coasts are drawn at their true width close in; they were two to three times too wide.
- *Plate edges.* The noises that feed the carving ride on the crust and jump where two plates meet, and every jump was cut into a ruled cliff (90, 300 and 420 Ma). They are now read in the frame of each plate among the four nearest cells and mixed.
- *Tilted views* stretch heights 4.5 times close in, 15 far out (`exag`).
- *After a move in time* the new close ground waits until its finest tiles are in, under the carried ground (`_pyrHold`), so ridges no longer go broad and then fine. A window laid afresh left level 4 out (`Math.min(3,L+1)`), so a pan at the closest zoom showed level 3.
- *Storms* (`storms()` in `CFRAG`). Sizes spread log-normally about a middle set by latitude, by the open ocean around the storm, by the warmth of the age (which lets storms live nearer the poles, where the giants are) and by the length of the day (19 hours at 1000 Ma holds them about 10% tighter). Today's stop at 2,200 km across, the widest on record; a hothouse's reach about 3,700. Warmth alone does not enlarge tropical storms in the simulations, and here it does not either.

The world sheets are baked without carving, and storms are not in them, so none was baked again.

### 5.31 Sand, coastlines, fresh water to scale, and Madagascar (3.36, 2026-12-31)

**Why.** August asked for better deserts, for coasts that are not flat and smooth, for lakes and rivers to scale, for lakes that do not run into the sea, for strips of land offshore that look like islands, and for Madagascar's name. All of it is in `FRAG` except where noted, and all 251 world sheets were baked again.

- *Sand.* `ergToday` places the 27 sand seas of today; older ages take theirs from dryness, low relief and a noise. Sand stops at mountain feet (`se`, a gate on slope), buries gullies and dry beds, grades from cream to orange toward its rim (`rim`, `iron`) and trails off downwind. From orbit a sand sea is smooth: Sentinel-2 at 1 km shows dunes at about 2% of tone, so dune lines are faint from afar and strengthen below 1 km a pixel (`near`, `duneC`).
- *Old dry ground* no longer changes tone in steps along plate edges, and its fine octaves are each turned (`TR`), which took out a corrugation.
- *The coast line.* The baked distance (§5.16) is smooth over 15 km. `shoreRough()` adds six octaves from 54 km down, each turned: narrow inlets where rock meets the sea, long bays and barrier islands where sand does. `mouthKm()` opens estuaries or builds deltas at mapped river mouths. Capes and gulfs of 100 and 50 km bend the older coasts (`crO` is 0 today, whose coast is surveyed). `gShoreKm` is divided by the gradient of the roughened field, or beaches would be several times too wide in inlets.
- *Strips into islands.* Where the heights keep narrow land that the coast line puts at sea, the map's cells left an unbroken ribbon at one distance from the shore, or a row of beads. It is broken by gaps every 40 to 120 km and the lowest scraps go under.
- *Lakes and the sea.* The lake maps of old ages hold a band of false lakes along many shores. A lake within about 20 km of the sea is cleared, by the baked distance in the lakes' own texture.
- *Fresh water to scale.* River half widths are `0.065*2^(1.5*size)` km: 130 m across for the least drawn, 350 m for a Rhine, a kilometre for a Mississippi, 3 for an Amazon. They had stood at four times that. Today's lake outlines ran 3 km wide on every side, since a 10 km cell that a lake touches is all lake; they are trimmed and their stepped corners cut. Fjords and drowned valleys follow the same rule, are drawn today only where it is cold enough, and not at all on Britain and Ireland, whose firths are on the survey.
- *Inland seas* had faint squares at middle zoom. The outer shelf's blue (3.34) faded in between 2.4 and 1 km a pixel, so tiles of two sizes side by side differed in tone. It now holds at every zoom.
- *The timeline in motion* (`LFRAG`). The carried ground holds what the close ground has over the world picture. Where one said land and the other sea, that difference was a glowing orange fringe on dry shores; it is left out, and old surf no longer rides out to sea.
- *Madagascar* (`features.py`, `biota.py`, `feature_art.py`): named from 88 Ma, when it left India, to today, with its own life cards. The label was spliced into the shipped `labels.json`, since a full rebuild also nudges fifteen others.

### 5.32 Close ground that keeps up (3.37, 2026-12-31)

**Why.** August still saw ground arrive late on a zoom and a drag. Measured on the Mac: a zoom from 3 to 1.35 in a second and a half needs 334 tiles, about 75 a second came, and the view was sharp 5 to 8 seconds after it stopped. A drag at zoom 1.5 fell to two thirds covered.

**What held it up,** in the order it was found:

- *The carving.* `build/carve.c` is `carve()` and `pack()` of `web/carve.js` again in C, with a bucket queue for the flooding and SIMD for the rest. `build/build_carve_wasm.py` compiles it and writes it into `carve.js` as base64 (26 KB). `fast()` runs it and gives null where there is no WebAssembly SIMD, and the worker falls back to the JavaScript, which stays the reference: `build/carve_test.js` compares the two at all four levels. It is about three times faster (a level 4 tile takes 40 to 50 ms with all workers busy). The two break ties between equal heights in a different order, so single channels differ and the ground does not: 2 to 6 m on average.
- *The card's share.* A tile cost it 5.5 ms. The carving's inputs took two runs of the terrain shader; `uCarveIn` 2.25 packs both into one, two values to a float, and `TectonicCarve.unpack()` takes them apart in the worker. The ground pieces (`GRFRAG`) ran at full size over inputs of half size; they now run at half size and are spread over the plane.
- *Bursts.* Work is handed out by how far behind the card is (`_pyrBehind()`, `PYR_LAG` 30 ms), at most about 15 ms of it a frame. The longest frame in two fast zooms and a drag is 21 to 25 ms, where 3.36 had 47 to 90. (Copying the canvas for a contact sheet adds a pause of up to 600 ms of its own: time frames in a run without pictures.)

**Looking ahead.** `_pyrAhead()` follows how fast the zoom and the middle of the view move and asks for the box half a second on, coarse levels first, from the middle of that box. While the view rests, `_pyrSpare()` goes on to a margin, one and two levels finer in the middle, and a wide ring of the coarser levels. Memory for tiles is 960 MB on a large card with twelve or more cores, 640 and 170 below that.

**The change itself.** A tile fades in over 560 ms (320 before), and the window is laid at most 45 times a second.

**Result** on the same moves: the zoom is nearly the finished picture as it stops, and all of it is there about 2 seconds later. The drag stays 99% covered. At 100 Ma 85% of the view is sharp three quarters of a second after the stop. `APP.pyramid().prof` gives count, mean and longest time of every stage.

**Cards.** The place card, About and the Update Log have a `.cardhead` that holds the name and the close button and stays at the top while the rest scrolls.

### 5.33 Ice at its own scale, and ground that is there (3.38, 2026-12-31)

**Why.** August: "our glaciers, ice caps etc still look somewhat unrealistic and artificial, and out of proportion", snowball ages included; and "there is still a noticeable lag/pop in when zooming in or panning".

**Where the ice is.** The `_i` map is 1024x1024 now (land above, sea below, each at the grid's full width) and the small-field stack 1024x2048 (`STK_H`).

- *Today* is all of Natural Earth's glaciated areas, 1,834 outlines (`build/present_ice.py` writes `present_ice.json`). A texel is 40 km, so an ice mass over `SHEET_KM2` (600) is drawn from its outline, and a smaller one, with everything between 48 N and 48 S, is a mountain glacier the shader places by height. For those the map says how far to move the glacier line from where the climate puts it, so the Alps and the Himalaya carry about what the survey found: the blue channel less the red, 20 m a step, zero at every other age.
- *Other ages* keep the centres and the areas of 3.28 (§5.23). `even()` smooths crust noise over plate seams, where it cut corners into margins, and a snowball's seas are closed to the pole.

**How it looks** (`FRAG`; the pictures compared were satellite views of the Himalaya, the Alps, Vatnajökull, Patagonia, Greenland, Antarctica and the Arctic pack):

- *Mountain glaciers.* Snow was drawn by height alone: every ridge white, every valley dark, a fern over the whole range. With the carving there, ice fills hollows and valley floors, runs down as tongues one to three km wide, and leaves steep walls bare (`cvT`, `cvS2`, `cvH`, `wall`, `cirq`, `tng`). Where no carving is drawn the pixel takes the share that is ice.
- *Sheets.* A sharp margin with outlet glaciers through the hills at its edge, a grey melt belt on a warm margin only, faint flow lines down the map's slope, and nothing of the bed inside (`nunIce`): buried coastlines used to shade through Antarctica.
- *Sea ice.* Solid pack within, brash and swirls at the loose edge, thin leads. `iceCrack()` measures the true distance to a cell's border; the difference of the two nearest points, used before, made splinters. Ice shelves are solid.
- *One light.* The sea's shading is twice as strong as the land's, so sea ice came out brighter than the sheet beside it. Ice is lit as land wherever it lies, and the normals under it are flat.
- *Snowball.* Sea glaciers with flow lines, bluer where the wind keeps the ice bare near the equator, healed cracks, few and narrow leads. The dust belt and bare ground of 3.33 stay.

**Why ground still came late,** each cause measured on the Mac with the picture compared, block by block, to the finished one:

- *One pass at a time.* A pass of the terrain shader costs the card about a millisecond however small the picture, because each waits for the one before. A tile took five. `_batchRun()` gathers a frame's work and draws it together, up to 16 cells in one picture: 0.9 ms a tile where it was 4.7.
- *The page's share.* Taking a tile's inputs over and handing it to a worker is a millisecond of the page's time, and 4 ms a frame were allowed: about 200 tiles a second, whatever the machine. It is 8 ms while frames come at full rate. Up to 24 workers.
- *A list that never finished.* A child tile is cut from its parent's ground, and with a busy background the parents the view needed were the first let go: some views stayed coarse for good. `_pyrTrim()` now keeps what tiles still waiting need. The kept ground takes 5 bytes a cell (`keepPar()`, was 12), and 400 are kept (170).
- *The window.* While zooming in it is laid finer than the view, with a narrower margin.
- *Sharpening at rest.* Tiles a level finer than the view, cut ahead, were laid as they came, so the middle of a finished picture sharpened a second later. They are held until the view calls for them. A tile fades in over 360 ms.

**Result.** Zoom 3 to 1.35 over Tibet in 2.5 s: 0.3 s after the stop 2% of the picture lacks its finest detail, and none after 0.6 s; in 3.37 it was 83% at the stop and 8% still 2.4 s later. Zoom 3 to 1.25 over the Andes in 1.2 s: finished as it stops. Drags at zoom 1.25 and 1.4: never more than 6% behind, mostly none. Longest frame 20 to 27 ms. `/mnt/project-files/tools-mac/bench.js` holds the test.

### 5.34 Ice that travels, real ice, and a sharp ambient page (3.39, 2026-12-31)

**Why.** August, of 3.38: playing between the snowballs "we no longer see ice move down to the equator and back"; "the cracks still look disproportionately large, and the texture looks thin and artificial"; "our ambient mode resolution is very blurry".

**The edge travels.** Playback draws two pictures and mixes them, so an interval that begins without ice and ends frozen to the equator showed a white veil thickening everywhere at once.

- `iceMix()` (`web/shaders/_icefront.glsl`, shared by `FRAG`, `LFRAG` and the ambient page): where one age has ice and the other none, a place freezes when its own cold calls for it. For that the `_i` maps keep how cold a place is far past the edge (`tile()` in `ice_field.py` compresses beyond 7 units and no longer cuts), and an ice-free age carries a graded field too (`no_ice()`).
- The globe in motion has no fields, so `build/build_icefront.py` writes every age's ice map into one picture, `web/icefront.webp` (16 by 16 cells of 256x128, 210 KB), and `iceShare()` (`_iceshare.glsl`) turns the pair's maps into the share of the later picture here. The edge is ragged at four sizes.
- Cold is not spread evenly over the globe, so the edge shot over the tropics and then waited. `web/icefront.json` holds, for the 43 intervals where the ice changes most, the clock bent so that equal times cover equal areas (`iceClock()`).
- `?front=0` turns it off. **After `ice_field.py`, run `build_icefront.py`.**

**Real ice.** `build/ice_atlas.py --fetch` reads fourteen scenes of Sentinel-2 at 140 m, and the default run cuts sixteen pieces into `web/imagery/ice.webp` (190 KB): closed pack, broken pack, the snow of a sheet, bare ice. `GRFRAG` lays them as it lays real ground (`iceLay()`), each at its true size and turned its own way, and `FRAG` says which kind lies where (`gIceK`, the fourth number of the second fact).

- *Cracks.* A lead is a few hundred metres to two km wide. The drawn network was three to five times that and is gone, on pack and snowball both; what cracks there are come from the pictures.
- *Pack.* Open sea was never given carved tiles, so pack had no picture. `icySea()` asks the ice map, and such a tile gets the fourth plane alone (`_flatPx`).
- *One tone.* Lakes of open water 10 km wide in a piece came round again every 40 km and read as wallpaper. The slow tone is taken out of each piece; the shader makes its own.
- *Snowball.* Blue ice with wind-drawn snowdrifts, dry valleys with an edge, and sea glaciers that end in a cliff where they had faded like fog.
- *Sheets.* Lit more gently, which removed the grey rim along Greenland's west side.

**The ambient page** drew sheets half the app's width at 1.5 pixels a CSS pixel, smeared: three to four pixels to a texel. It draws the 4096 sheets now at up to two pixels, magnifies them by Catmull-Rom with a light unsharp step, and adds a grain between the texels where the picture is rough (`AFRAG`). A small or saving machine keeps the lean set (`LEAN`; `?res=2048` and `?dpr=1.5` ask for it). It had also asked for the sheets of 3.36: its version constants had stayed behind, and `build_site.py` now refuses when they differ from the app's.

**Measured** in the Mac's browser pane: playback from 745 to 693 Ma at 3 Myr/s, 1,652 frames, the slowest 34 ms; the ambient page from 724 to 688 Ma at 2 Myr/s, the slowest step 18 ms, no frame held.

### 5.35 Crust in motion, whole skies over the poles, and no squares (3.40, 2026-12-31)

**Why.** August, of 3.39: "there is a distortion at the poles sometimes"; "sometimes clouds seem to cling to coasts or avoid coasts"; "a brief pop in where large squares will lag when panning"; and, of the timeline, "the earth/land moves in stilted and unnatural ways ... we should show real motion of land and sea crust in a natural way when the timeline moves at any speed".

**Which crust is here now.** A point of the globe used to ask the drift map how far the crust under it *at the keyframe* would go, and looked that far back and on. That holds only where a whole neighbourhood moves alike: the sea ahead of a continent did not know what was coming, a plate edge cut the picture along a line that stood still, and every five million years began at a new constant speed. `index__MVFRAG` finds it instead, on a 1024x512 map, a few passes a frame (`motionStep()` in `app.js`):

- The drift of a keyframe is evened out over about 200 km, land counting thirty times as much as sea, so two lands that meet share the shortening and a rift opens over a belt.
- The path runs through the keyframes on the mean of the speeds before and after (a cubic), so nothing starts or stops at one.
- For each point the crust that has come there is looked for from thirteen sides. Where two plates claim it, the higher ground rides over.
- Where ground is drawn out, each point takes the picture that knows the place (`mvShare`): the older one's sea floor in a rift, the younger one's over a trench.
- `FRAG`, `LFRAG`, the vertex shader and the ambient page read the map through `_motion.glsl`. At a keyframe nothing changes, so no sheet was baked again.

**The drift fits the maps** (`build/drift_fit.py`). Plate rotations and height maps come from different sources and disagree: from 95 to 90 Ma the Andean coast of the maps lies 200 km from where South America's rotation leaves it. Every such coast was drawn twice and jumped at the keyframe. The fit carries one map to the next, finds what motion is left between them (TV-L1 optical flow on shore, shelf and height) and adds it to `_v`. Land drawn twice fell from 15.9 to 11.8 % at 90 Ma, 11.9 to 8.1 % at 60, about 21 to 7 % in the future half. A correction may strain land by a fifth of itself in an interval; more is evened out (`calm()`), or a sea that floods a continent's middle combs the land around it into streaks. Rotations, slots and labels are untouched. **Run it after anything that rewrites `_v` or `_e`**; it knows by hash what it has done.

**Close ground travels with its crust.** Each piece of finished ground carries a trace of where its crust was (`trc0`, `trc1`; passes 3 to 6), along the same paths as the picture, where it had been turned plate by plate. It fades where its crust has been sheared (`kept()`).

**The two pictures hand over.** Broad tones still blend. The grain passes from one to the other place by place, so the globe no longer blurs and sharpens every five million years. A sea comes in low ground first over most of the interval (`shoreMix()`), where it had stood there at once at the end.

**Clouds.** `index__SKYFRAG` gathers what the ground does to the air (land, rain, cold-water deck, height) over 90 to 300 km on a 512x256 map, and the cloud shader reads only that, a little to one side by a slow noise. No rule switches at a coastline, and a deck ends by losing cells. Poleward of about 66 degrees the sky is a turned piece of the observed picture from the middle latitudes (`capSky()`), since the picture's own top rows are a few clouds drawn out round a circle, the star August saw.

**No squares.** A tile of close ground faded in whole. Now each corner has its own share, which rises only when all the tiles that meet there have come (`_pyrCorners()`), so new ground arrives as a slope one tile wide.

**Measured** in the Mac's browser pane: playback at 3 Myr/s from 150 and from 220 Ma, close in, 2,700 frames, the slowest 52 ms, the middle one under 6; at 10 Myr/s 38 ms; a drag at 45 degrees a second with clouds 27 ms; a zoom from 3.2 to 1.35 and back 26 ms.

### 5.36 Crisp ground at every distance (3.41, 2026-12-31)

**Why.** August, of 3.40: "about a 1 second gap when the timeline is moving while panning"; "when moving in general, the earth tends to take a fuzzier resolution"; "sometimes severe global lag/pop in when zooming in and out"; "our land at very zoomed out levels is still pretty blurry"; "the most severe global pop in tends to happen after moving the timeline, then moving the globe".

**Tiles straight to the screen.** Finished tiles were laid into a window, a flat picture round the view, and the globe read that. It was capped at 16 million pixels, so on a large screen one of its pixels covered one and a half of the screen's; it was laid afresh, in a frame of its own, whenever the view outran it; and playback carried only a difference picture of it, which covered what had been in view. Now tiles live in a stack of pages (`_stack`, a texture array of up to 1,600) and are drawn in a few instanced calls into a picture the size of the screen (`pyrWindow()`, `index__TVERT`, `index__TFRAG`). The globe's shader reads it pixel by pixel. A tile goes in as its difference from the broad tone of its own age, so the broad tone of the moment can be put back under it.

**Tiles belong to an age.** `_pyr.ref` is the one being made; the ones before (`_refs`, up to four) keep all their tiles, in view or out of it, and are drawn where their crust has moved since. The way there is found by `index__FWFRAG` (Newton, from where it was a frame ago) through the trace of 3.40. So the globe can be turned while time runs. In playback `pumpRoll()` makes the ground of a keyframe ahead. Pages run out in the order of `_pageFree()`: ages gone by that nobody sees, tiles the view has left, and last what an older age still shows.

**What is drawn first.** After a move in time the view still shows the older ground and looks whole; what it lacks lies round about. `_bareFirst()` puts tiles no older age shows at the head, then the coarsest level of the whole planet, then the view at its own age.

**Which tile is on top.** A new tile covers an older age as soon as it is as fine as the view asks for in its place. That was one level for the whole view, and under a leaning camera the far ground stayed under the older age. A coarse tile magnified more than about three times fades toward the broad tone (`uMag`), or its ridges, lit for cells of 5 km, stand there as a field of soft lumps.

**Level 5.** 300 m a cell, over its parent's carved ground.

**Plains have valleys.** True to scale a plain's slopes are too small to light, and from far out every lowland was a wash. In `FRAG`, small slopes of carved ground are lifted and large ones left (by stretches, `seamNoise`), and a tone follows how far a place stands above its surroundings, against its own country's relief: green threads up the hollows where it rains, pale washes where it does not. Bare country also has a patchwork of dark stone and pale gravel with an edge between.

**Clouds at half width.** On canvases over 5 million pixels the two cloud shells are drawn into a picture of half the width (`_cloudsApart()`), afresh every second frame. They had taken 16 of 19 ms a frame at 17 million pixels.

**Smaller things.** Buffers between page and workers go round (`_slabs`), where a fresh one per tile brought collection pauses. The quality governor no longer lowers the resolution for one hitch. Up to 30 workers, started one by one. The shaders of a first move in time are drawn once, a few pixels each, while the page starts (`_warmDraws()`).

**Measured** in the Mac's browser pane at 5800 x 3000: a zoom from 2.6 to 1.35 and back with clouds, middle frame 24 ms, 95th percentile 33 to 39 ms, worst of a repeated run 60 (3.40: 111 before the clouds changed). A view of 900 tiles is whole about 4 s after a move in time and shows ground of some age all the while.

### 5.40 Rocks, deserts and volcanoes (3.44, 2026-12-31)

Third of five releases from the list toward Google Earth (items 5, 7 and 11).

**What the ground is made of.** Until now a basalt plain or a red basin lay where a noise fell. `build/rock_map.py` walks each piece of crust back through the older keyframes: a warm shallow sea leaves limestone, low dry land leaves red beds, a flood basalt leaves lava, an arc leaves ash, and high ground loses its top bed first. The result is the twelfth field, `_g`, for all 251 ages (17 MB): lava, limestone, red beds and sand at 1024x512, salt, live volcanoes, the wind's turn and the distance to a rift at 512x256. It rides in the stack texture (`STK_H` 2816, band `g`), so no sampler was added.

**The mapped rock of today lies over it.** GLiM at half a degree (Hartmann & Moosdorf 2012) decides at 0 Ma and fades with age, a third left at 40 Myr, because the bed on top then was another one. Tested against that map, the rule alone is a weak guide to single places: it puts 4.6 times as much lava where lava is mapped as elsewhere, and 2 times as much limestone, but only one in five cells it calls lava is lava. Its totals are right (7.9 % of the land against 6.9 % for all volcanic rock; limestone was twice too common and was halved).

**Salt where it was found.** 1,630 dated gypsum and salt beds of the last 410 Myr (Cao et al. 2018, after Boucot et al. 2013) mark the pans of their own ages, where the model has the ground dry. The same table is a check on the climate: recorded coal lies on ground the model calls dry in 13 % of cases (27 % of the land is dry), glacial beds on ground below 5 C in 63 %. Salt beds lie on dry ground in only 31 % (25 % of the land), 47 % since 66 Ma and 13 % before 300 Ma. So the model's old deserts are not in the right places; see MODEL-GAPS.

**Sand goes where the wind takes it.** Loose sand is taken from dry low floors, carried down the wind bent round high ground, and dropped where the ground rises. The seas' edges fray along the wind. Each hemisphere had been given the other's dune direction (7.140). Dry basins get white pans and threads, and a pale gravel apron with braided washes lies at the foot of dry mountains.

**Volcanic country** (FRAG, "VOLCANOES, RIFTS AND CRATERS"). Cones stand in fields behind trenches, over plumes and along rifts, some with a caldera, a lake, a lava tongue or a snow cap. A continent that parts has cliff behind cliff facing the rift. The eight widest craters of an age show at their crust's place for as long as `sl` in hotspots.json says. All of it is off today, where the real ground has its own, and comes in between 1.5 and 6 Ma.

**Faults found by outside review.** Two other models read the code of 3.42 and of this release. Fixed: failed sea-floor sheets kept their place and their tiles never asked again; a lost graphics context left the work counter up and the stacked maps empty; the relief deficit of the second keyframe was read from two other maps' rows (wrong since 3.38); ice hid the floor test; eruptions were counted twice where the time step grows; and rock colour leaked where the map has none, more so from far off. The rock map of 1000 Ma was empty, because its walk had no older age to start from; that state now stands for 100 Myr. Lava tongues were cut off at the edge of their grid cell.

**Speed.** The first version took 15 to 35 % longer a frame in playback than 3.43. Most of it was noise reads for ground that had no cone, crater or sand, so each group now ends early and shares its noise. At 5800x3000 on the Mac Studio the median frame is 27 to 44 ms against 25 to 61 ms in 3.43 (300, 60, 450 and 180 Ma).

### 5.41 One planet before and after loading (3.45, 2027-01-01)

Fourth of five releases from the list toward Google Earth (items 8, 10 and 12), with August's two notes on 3.44: ground that pops in when the age changes, and deserts that still looked wrong.

**The world sheets are laid from finished ground.** A sheet was the terrain shader run once over a flat picture: no cut valleys, none of the real ground or sea floor. So the globe in motion, and the globe before its close ground had loaded, was a grey and blurred relative of the finished one. `sheetFromGround()` in `app.js` makes all 328 tiles of the first level for a keyframe, as for a view, and lays them side by side. `bake_sheets.py` drives it, a second a sheet on the Mac Studio, and `--lean` cuts the 2048 set from the same pictures. `_newlook.glsl` and `uOld` are gone.

**The view first.** After a step in age the tiles of the view were made after the coarsest level of the whole planet, and behind them each batch of ninety parents waited its own 0.9 s for sea-floor sheets. Now the view goes first, the floor sheets for all of it are sent for at once, twice as many cuts are out on a strong machine, a read counts for what it costs the card (a sixth of a drawing), and finished tiles reach the stack by a blit (1 to 2 ms a batch where a copy took 5). At 5800x3000 on the Mac Studio a step at zoom 1.25 (747 tiles) is whole in 1.7 to 2.8 s, and took 7 to 9 s in the same test before.

**All at once** (`_pyrHolds()`, `_pyrRaise()`). Tiles were shown one by one as they came, so for seconds the picture was a patchwork of two ages. Where older ground (up to some 35 Myr off) covers the view, it now stands, carried along its crust, until the last needed tile is there, and then the two dissolve. Where there is none, the view sharpens a level at a time, each when all of it has come. What a pan brings in from outside is shown at once. A step left before it was whole leaves nothing behind. A coast drawn before its floor sheet came is cut and drawn once more when the view has all it needs.

**Rain moved toward the record.** `record_rain.py` shifts the rain toward 1,893 dated salt beds and 5,354 coals (Cao et al. 2018, after Boucot et al. 2013), 1,500 km wide at half strength, then 480 km wide. Tested on beds left out of the fit, salt on dry ground rises from 51 to 62 % (66 to 10 Ma), 44 to 67 % (145 to 66), 35 to 66 % (252 to 145), 34 to 54 % (300 to 252) and 15 to 35 % (420 to 300), and less coal lies on dry ground in every window. Rivers, rocks and plants of those ages follow.

**Whole deserts** (GRFRAG, `desertTiles()`). Dune lines drawn by formula along the wind looked like brushed fur close in. `desert_atlas.py` reads twelve pieces of real desert, 600 km wide, and FRAG now says only how likely sand is at a place. The pieces are strewn 240 km apart, turned so that their dunes follow the wind of the age, and the piece whose own sand lies where sand is likely wins. So dunes come with the rock, gravel and pans that lie between them in life.

**Woods with an edge.** Plant cover comes from rain maps in 20 km cells and faded from forest to grass like a mist. A noise now decides place by place, so a wood ends at clearings and outliers, and before land plants wet ground carries thin films of microbes.

**Coasts.** A hard coast that the sea has drowned has a crowd of islets before it. Old shelves vary in width as today's do. Where three plates meet, the choice of the far plate is read a little way off, which took the last square steps out of the sea floor. No two volcanoes are alike: each has its own age, stretch and collapsed side.

### 5.42 Smooth time, close in (3.45.1, 2027-01-01)

August: "we still have significant stuttering and flickering when moving across the timeline, when zoomed in". Filmed frame by frame and timed in a Chrome window on the Mac Studio; Astra read the playback path beside it.

**An even clock** (`loop()`). Time stood still at a keyframe until the next pair's files were there, then went on by the whole of a slow frame, up to 1.5 Myr at once: 57.00 to 56.87 Ma in 3.3 s, then 55.37 in one frame. It now looks two pairs ahead and brakes before an edge whose files are missing (`loop._v`), picks up speed again after, and counts a frame slower than its neighbours as one of them (`loop._fm`).

**Whole ground, less often** (`pumpRoll()`). Playback made new ground for every keyframe, a dissolve every 1.7 s at 3 Myr/s, a level or two coarser than at rest and shown tile by tile. New ground now comes every 10 Myr or more (`ROLL_MYR`), as fine as at rest. It lies under the older ground from its first tile on, so it shows at once where the older has nothing left to say and nowhere else, and rises over it in 1.1 s when it is whole (`_refW()`, `up1`); the next begins at that moment. The first one after Play is meant for an age the clock will not have passed, two grounds are at most 15 Myr apart at 3 Myr/s, and a ground keeps the level it was begun at.

**What hides what** (`_oldRefs()`). Ground made for an age still ahead has gaps where its shore or its folds have yet to come, and the older ground that filled them was dropped when the new was done. Newer ground hides older once the clock has reached it, or where both lie on one side of it.

**How far ground has kept its shape** (`keptAt()`, `index__TVERT`). Ground that has been crushed or drawn out since it was made is taken away. The test looked from four points round a corner back to the keyframe ahead, all four by the way of the middle one, so the crushing of a whole interval counted from its first moment: over India nearly the whole picture went soft in one frame at 45.0 Ma and stayed so to 30 Ma. Each point goes its own way now. A milder verdict (`uLoose`) keeps squeezed ground at the very bottom of the pile while nothing else has detail there.

**The crust that will come** (`_rollNeed()`). Ground was made for what lay under the view when it was begun, and is looked at for some fifteen million years after. India goes a whole screen north in that time and ran off it: soft from 43 to 33 Ma. Points across the view are asked which crust will be there a moment from now, at the ground's age, and 5 and 10 Myr on, and the tiles that crust lies on are made, what is soonest in view first. Until all of it is there, new ground is drawn under the older ground and shows only where that one has run out.

**Steps.** `jumpTo()` bound the new age's maps before the ground on screen had noted where its crust was, so that ground fell back on plate turns; `ageStep()` goes first. And see trap 7.148.

### 5.43 Down to the ground, and storms with lives (3.46, 2027-01-01)

The last of the thirteen improvements, and two asks of August's: storms that "form and dissolve naturally and blend naturally w the clouds around them", and a version number under the title.

**Two levels more.** The carving and the tiles go on to level 6, 153 m a cell (`LEVELS` in `carve.c` and `carve.js`, `PYR_TOP`), and the camera to zoom 1.05, 320 km up (`ZOOM_IN`). The radii of the carving's blurs are held to 16 cells at the finer levels, where they covered most of a tile for nothing.

**Ground at 60 m.** The pieces of 3.32 hold nothing finer than 670 m. `build/close_atlas.py` cuts thirty-six places of 31 km from the same Sentinel-2 composite into `web/imagery/close.webp` (3.1 MB, fetched after the other pieces and never on a slow machine). Each is kept as how it differs from its own surroundings over 2 km, so it adds gullies, fans, tilted beds and tree crowns and changes no colour. `closeTiles()` in `index__GRFRAG` lays them from level 5 on by the rule that picks the larger piece there. Without the file the finest level is 5.

**A storm is a thing now** (`stormStep()` in `app.js`, `storms()` in `index__CFRAG`). Storms were worked out at each pixel from the clock and the age, so one that lost its warm sea was gone in a frame, and the clouds round it took no notice of it. Six places now each hold a storm with a life: born over warm open sea, it drifts with the trades and then the westerlies, and its strength eases up and down and dies over land, over cold water or of age. It is loose and ragged at both ends of its life, winds the clouds round it in as it turns (`stormWind()`), and takes their place only at its heart. The weather goes on while time moves; it used to stand still.

**Clouds close to.** The fine wear on a cloud's edge was carried by the wind for a minute of the weather clock and combed into threads; it has a life of twelve seconds now and is worked out once a pixel (`fineSky()`). From 1,900 km up down to 450 the clouds part: a field with a point every 10 km is a blur over ground of 150 m.

**The version** stands under "Deep-time plate reconstruction". `build_site.py` writes it from the newest entry of the update log.

**Ground that keeps up with India, a little at a time.** While time runs close in, the ground for the next age has to be read back from the graphics card, cut in the workers and drawn before its crust comes into view. Nine tenths of the page's time for it went into `getBufferSubData`, 0.8 ms a tile, and the workers stood idle: India's ground for 45 Ma came at 40 Ma and the land was soft in between. While the view rests, eight tiles now share a buffer and one fetch (`READ_N`, `_batchRun()`, `_pyrHarvest()`). In playback that made the frames uneven: a fetch waits for everything the card has in hand, however small it is, so one in every third frame waited 31 ms and the next two nothing. There two or three tiles go together and exactly one fetch is made a frame, a short wait each time. `_pyrPace()` works to a date: the ground is to be whole about half way to its age, a date fixed when the ground is begun (`R.far`). `_mo.rate` and `_mo.rollS` go by what the card could do, or a calm pace would ask for coarser ground. The clouds, drawn anew in every frame of playback, were what filled the card, so on large windows they are drawn at a third of its width while time runs; at full size the two look the same.

Measured in the Mac Studio's Chrome at 5800 by 3000, 95th percentile of a frame, 3.45.1 against 3.46: Africa 110 to 85 Ma 27 and 28 ms, India 54 to 32 Ma 30 and 34 ms. India's ground holds about a third more fine detail in motion at 38 and 36 Ma, and more at 34 Ma. It is still softer than at rest.

**The way back, asked at the corners (3.46.1).** Each pixel of moving ground used to follow the two motion maps back to the place its crust came from: eight points of those maps and four turns of a sphere, in every layer. It was the dearest pass of a frame. The maps have a point every 20 to 40 km and a tile's mesh one every 6, so `index__TVERT` finds the way at the corners and hands it on. A pixel still finds it alone where two crusts meet (`mvOne`), near a pole and on very coarse tiles (`vFine`). Ground that counts for nothing leaves before its textures are read, and tiles well outside the picture are dropped. In the Mac Studio's Chrome at 5800 by 3000, 12 runs each: 95th percentile over India 34.8 ms before and 28.8 after, over Africa 29.1 and 27.1. In 26 comparisons there was no hole and no missing tile. `kept()` must run for every pixel, also on the short way: it reads its neighbours' differences.

What is left in the slowest frames is waiting for the graphics process, often beside a map upload. The long single freezes came mostly while the Mac Studio's memory was full (15 of 72 runs, and 1 of 28 after memory was freed); they sit in Chrome's `SwapBuffers`, outside the page.

**A leap while time runs.** The ground being made for an age near the present still counted as ahead after the clock was set back to 450 Ma, so nothing else was made and the land stayed soft. `pumpRoll()` drops a goal that lies more than 30 Myr beyond the plan.

**Storms on the weather's clock.** At rest the globe is drawn every few frames only, and storms timed by the frame ran at a third of the clouds' pace. `stormStep()` reads `uWeatherTime`.

**No second coast at sea.** The slope of an old sea floor is taken from eight taps round the pixel, and a tap that fell on land was dropped outright: each printed the coast again 30 to 60 km out, as the straight edge of a pale patch (450 Ma, 20 E 20 S). On a reconstructed floor a tap now fades out over its last 420 m.

**Lakes read one way.** `lakeField()` in `index__FRAG` reads the lake map both for the picture and for the heights the carving cuts from. Two readings had left flat, ruled aprons round the lakes. Large lakes carry no salt pan before the last few million years. Small ones have arms and bays close to, and today's warm plains are no longer given lakes and craters they do not have (`smallLakes()`).

**Where crust leaves the plates** (slot 47) the plate map has no seam, and its 39 km cells showed as a staircase on the sea floor at 150 Ma. The edge is now read from the four nearest cells.

**Ice laid along its flow.** The pieces of real ice in `index__GRFRAG` are turned to the direction the ice moves (`iceLay()`), and bare blue ice has flow lines. Turned at random they read as scribble. Melt ponds are no longer square.

**The Nile has a green delta** at the latest ages. The close tiles draw it, and since the bake of 3.51 the world sheets hold it too.

### 5.44 Water and woods, drawn out (3.47, 2027-01-01)

August's picture of pale rounded blocks in an inland sea was the great lake of 145 Ma. Code in `index__FRAG` only; no field and no sheet changed.

- **A great lake is one water.** `own` and `own2`, which say what kind of lake a place holds, were read by place over 90 km. That suits a pond; in a lake 900 km across the kind changed every 90 km, through a threshold. The larger the lake (`sizeL`, now a smooth count), the more both are held to one middling value. The variety comes from the floor instead: the map's depth is read at a bent place, since a great lake is stored as two or three flat steps, and `floL` gives the flat its shoals and hollows.
- **`drawn(m)`** bends a place on the crust at three sizes (7, 23 and 71 a radius) before noise is read there. Sand, weed and silt on old shelves, the finer half of the carbonate banks, the deeps of 3.45 and the lake floors use it.
- **Woods with an edge.** The belt where trees and grass share the country is narrower, the pattern is bent, less of it is a hard line, and where a valley is a pixel or three wide the hollows count for a quarter: they drew rows of dots at zoom 1.7 to 2.
- **Savanna** (`stip`) was one smooth noise at 46 a radius in the globe's own frame: round spots 100 km across, with the land sliding under them. Now bent, in three sizes, on the crust.
- **The card taken away.** `_stackInit()` asked for its 1,600 pages while the context was still lost, failed, and set `_pyr.failed` for good: no close ground until a reload. It now waits (`isContextLost()`), and a failure for want of room is forgiven when the context returns. `cardGone()` speaks up when there is no card at all. A second cause left the whole planet grey: with the context lost, `pumpSheetStrips()` went on copying into nothing and marked the sheet ready. `loop()` now does nothing while the context is lost, and every sheet is let go and asked for again when it returns.
- **Sheets are one look behind.** They hold the lakes of 3.45, so a great lake shows its old blocks while the slider moves and for the moment before its tiles land. A bake is 350 MB more in a repository that holds 8.7 GB already, so it waits for the next change that needs one.

### 5.45 Faults and memory (3.48, 2027-01-01)

An audit of 3.46.1 on the Mac with two outside models, 19 claims, 18 of them true. `app.js` and `loader.js` only.

- **Maps ahead were thrown away.** `pumpRoll()` makes ground for an age up to six keyframes off, and `ensureBitmap()` let go of any map more than four off: the maps of that age were decoded, closed and decoded again until the clock came nearer (287 of 493 at 10 Myr/s). `_mapReach()` is the one limit now, for decoding and for the upload queue.
- **Each map is held once.** `_bmShed()` closes the bitmap when its texture is on the card. `_m` and `_p` are read by the page and keep theirs. What stays in `e.bm` is its size, so every test for presence still holds. Heights and rain go up as one byte a point (`?red=0` for four). `TEX_BUDGET` is 800 MB and holds eight ages where 950 held six.
- **Ground nobody waits for.** A tile cut for a view that has been left is let go beyond `PYR_IDLE` of them (`_pyrIdle`), and `_pyrTrim()` takes the list it is to spare: in playback it was given an empty one.
- **A worker that falls over** is replaced and its tiles are asked for again. Four falls in a row, with no tile between, turn carving off.
- **`grab()`** fetches what is needed once for the whole visit, and asks again after 3, 12 and 48 s.
- The loader answers a request repeated right after a seek called it off. The zoom's look-ahead no longer holds pages for tiles it does not ask for. A wider window makes a new tile list. A hidden tab stops fetching the small pictures. After a lost context nothing from before is kept. What the shaders still held of it is taken away too (`stacksLost()`): a picture closed after its first trip to the card cannot make a second.
- **Seven small maps** (`STK_BANDS`) live in their age's stack alone; `stackFill()` lets their own pictures go, and a stack that is let go has them decoded anew (`_inStack()` is the test for presence).

**Measured** on the Mac Studio at 5800 x 3000, 12 s a run, two runs each: at 10 Myr/s and zoom 2.0, 47 frames a second against 22 and 25 in 3.47, the 95th percentile 36 ms against 123 and 130, maps thrown away 25 of 731 against 241 of 865; the clock covers 110 Myr where it covered 60. The map store holds 116 maps in 793 MB where 79 took 991. The graphics process stays at 6.7 GB. Close in at 10 Myr/s the ground now comes 12 to 16 Myr late, since the clock no longer waits: that is for 3.49.

### 5.46 No more waiting for the card (3.49, 2027-01-01)

**Reading the ground back.** The carving needs heights that are drawn on the card. In Chrome up to 160 `getBufferSubData()` waits for everything the card has in hand, whatever the buffer, its usage or the delay after its fence: 5 to 20 ms a read in playback, 30 and more with the card full. WebGPU's `mapAsync()` does not wait. So `_wgPack()` writes the tiles' numbers as bytes into a corner of the page's own canvas just before the frame is drawn over it, hands that corner to WebGPU, and maps it some 100 ms later. It comes on where the median of 24 reads is over 2.5 ms, or at the second read over 20 ms. The first parcel is read both ways and compared bit for bit. One wrong number, a lost device or a canvas too small, and the plain way is taken for the rest of the visit. `?gpuread=0|1`, `APP.pyramid().gpuread`.

Measured on the Mac Studio at 5800 x 3000 (two runs each, a busy machine): waiting for reads 0.1 to 1.4 ms a frame against 9 to 17, the page standing still 6 to 35% of the time against 48 to 73%. Frames a second gain little (zooming 58 against 51), since the uploads now meet the full card in their place, 5 to 7 ms at 10 Myr/s.

**The valleys cut on the card** (`web/carvegpu.js`). Where Chrome runs without its compiler there is no WebAssembly and a tile takes a worker ten seconds, so 3.42.1 showed uncut ground there: ranges looked like caterpillars. (Square-cornered islands at 228 and 100 Ma are in the old height maps themselves; cutting does not cure them and every browser shows them. Today's coast is the surveyed one.) Such a browser still has WebGPU as a rule. `carvegpu.js` is all of `carve.c` as compute passes: the flood in blocks of 16 by 16 worked in turn until nothing changes (40 passes, then up to 80 more, each eight only if the eight before still changed a cell), the water gathered by pointer doubling (thirteen leaps reach 8192 cells), heights that many cells write to as whole numbers of 2^-18 m, the river mouths of level 1 found on the page. It takes and gives the same parcel as a worker, so `_cgWorker()` stands in the pool in place of them all. `node build/carvegpu_test.js 1,2,3,4,5,6` holds it against `carve.js` in software WebGPU: no basin left undrained, steepness 0.965 to 1.002 of the original, its rivers found at 99% of their cells or more. In Chrome with `--jitless` on the Mac Studio the Alps at zoom 1.3 (281 tiles) are whole after 4.1 s against 65.3, at 59 frames a second; a tile takes 11 to 15 ms, one of level 1 48. Where WebAssembly works the thirty workers are faster (5 s against 19 with all the surroundings), so they stay. Until it is ready the ground is drawn uncut and fades over. A lost device is asked for again twice. `?gpucut=1` uses it anywhere, `?gpucut=0` never; `APP.pyramid().gpucut`.

**No worms.** In the close ground of 3.46 open woodland (plant cover 0.55 to 0.80, over 4 degrees) had one satellite piece to itself, the miombo with its pale forked valleys, 31 km wide and laid every 13 km. The plains of 145 Ma were covered with it. Its crowns now come from the two forests and the grassland.

**The real ground twice as fine.** The facts that `GRFRAG` lays pieces by are drawn at half the tile's size, and the place on the crust was read from them as it stood, so the pieces came out in blocks of two by two pixels. `crustFine()` evens it between the cells.

**The globe comes to rest after playback.** `pumpPyramid()` may want nine tenths of the pages, but while older ages were still held it added the whole ring of level 1 on top of that. The last few tiles never got a page, so the work was never done, so the older ages were never let go, and they kept the ring in the list: after every playback the globe drew itself sixty times a second until the next reload. 3.48 did it too. The list is now cut to what there is room for, and a view that is whole with every page taken counts as finished (`_pyr.spent`).

Never two large maps to the card in one frame (`UP_BIG`). `APP.pyrStuck()` says what keeps the ground from coming to rest.

### 5.47 A level comes with the zoom (3.50, 2027-01-01)

**What was seen.** The close ground has six levels, each twice as fine as the one before. The next was wanted from one turn of the wheel to the next, and its tiles faded in by the clock: at zoom 2.57 and 1.79 the picture jumped, up to 2.2 times the usual change between two frames, or went soft and then sharpened by itself.

**Now.** A level is wanted a fifth of a zoom sooner (`PYR_EASE` 1.2), and how much of it shows follows the size of a pixel over that stretch (`pyrLevelW()`, `uTop` in `index__TVERT`): in and out are the same picture, and the clock has no part in it. The level under it stays drawn while the share is below one. The look-ahead reaches 0.75 s (0.55 before).

**At rest the finer level has it all.** Two levels mixed are softer than either; standing still at zoom 1.9 and 1.45 the first version was 5 to 11% softer than 3.49. So 0.2 s after the zoom stops the share glides to one in half a second, and back when the zoom moves out; on the way in it never falls. A level that is being left is let go only when its share has run out.

Measured on the Mac Studio at 5800 x 3000 against the old way: sharpness at rest the same at zoom 2.4 and 9 to 25% higher at 1.9, 1.8 and 1.45 (0 and 300 Ma); the largest change between two frames of a zoom 2.3 against 3.4; 60 frames a second both ways; at rest 2 to 6 s after a new view, the ground not laid again after that.

`?ease=0` is the old way, for comparing.

### 5.48 Twice the detail from afar, and coasts without corners (3.51, 2027-01-01)

**World pictures of 8192 x 4096.** The globe from far off, and the ground under every tile still on its way, is the world sheet of the age: 4096 wide until now, 10 km a texel at the equator. The new set is 8192 wide, which is all that the first level of ground holds (5 km). Three things stood in the way.

- *Memory.* Plain RGBA with its smaller copies would take 179 MB a picture, six at a time. `web/bc7.js` packs the picture on the card as it arrives: a strip of 256 rows a frame goes into a plain texture, a shader works out the 16 bytes of each 4 x 4 block (BC7 mode 6), a pixel buffer carries them into the compressed texture. 45 MB, as the 4096 set takes today; 1.6 ms of the page's time a strip; mean error 0.5 of 255 (47 to 50 dB). `node build/bc7_test.js` checks it in software drawing. Where the card has no `EXT_texture_compression_bptc`, or under 8 GB of memory, the 4096 and 2048 sets serve as before. `?big=0` turns it off.
- *The size of the site.* GitHub Pages allows 1 GB and the site has 0.8. The large pictures live in a repository of their own, [tectonic-earth-maps](https://github.com/augustg97/tectonic-earth-maps), on the same host. This repository keeps their manifest (`web/sheets8192/manifest.json`); `build_site.py --sheet-big-base URL` names the place (`window.SHEET_BIG_BASE`).
- *Slow lines.* A large picture is 2.5 MB. Where the last ones took longer to arrive than playback at its present speed can wait, the 4096 set is drawn (`_bigLate`), and so it is first after a jump when a large one takes more than 0.9 s, and at the opening when the page's other files came at under 40 Mbit/s (`_lineSlow`); at rest the large one is packed beside it and takes its place when whole. An age whose large picture fails keeps the smaller. One picture is decoded at a time: open, it holds 134 MB.
- *The bake.* `python3 bake_sheets.py --width 8192 --lean --quality 78`, which cuts the smaller sets from the same pictures, from finished tiles of the first level, as since 3.45.

**Coasts without corners** (`build/natural_coast.py`, `web/natural_coast.json`). On the old maps islands of 100 to 400 km are boxes (228 Ma at 20 E 6 N, 100 Ma at 48 W 21 N), bays end in right angles, and the plains of 30 to 90 Ma carry a print screen, cells a few metres lower every third or fourth, that drew as rows of dimples and, where the low cells lay under the sea, as rows of ponds (Australia, 50 Ma). The shader bends a coast by what is finer than 60 km, so none of it could be hidden there. The screen takes the median of the plain it lies in. From 20 to 285 Ma the shelf and the low ground are then shifted as a whole by crust-bound noise of 190, 90 and 45 km, 15 km in all (older and future maps have had this from `ground.py` and `future_ground.py`): both shores of a narrow island move together, so a bar 130 km long bends where a change of its outline could only nibble, and the ruled edges of banks bend with it. Then the distance to the coast is smoothed over 30 km and bent by crust-bound noise of 210, 95 and 45 km, both held to a share of the land's or the strait's own half-width, and every landmass under 0.6 million km2 is moved out or in until it has the area it had. Where land went under, its flat bed would end in a step along the old shore, a ruled sandbank (50 Ma, west Australia), so the bed and the floor beside it are made one slope. At no age does the land's share of the globe change by more than 0.26 points; up to 0.9% of the globe becomes land and 0.7% sea, all of it along the coasts. Today and the last 15 million years stay (today is surveyed; the strength grows from 15 to 35 Ma), and so do coasts above 900 m and the poles.

Order: after every other step that writes an `_e`; then `rederive_fields.py --ages ...`, `river_field.py`, and from `build_webdata` `build_labels()` and `build_life()`, since names step aside onto land or water and the life cards follow the names (`audit_all.py --quick` says so: "label home", "outside own range"). The marks of the earlier steps (`ground.json`, `map_seams.json` and the rest) are handed on. `drift_fit.py` need not run again: the share of land drawn twice between two keyframes came out 0.1 to 0.6 points lower than before at the four ages tried.

**Coast cells in the wrong colour.** The fourth plane of a tile's atlas holds the colour of the real ground on land and the slopes of the sea floor at sea. Read smoothly between the two it is neither, and the land cells along a coast came out blue or purple (0 Ma) or olive (older): about 11,000 to 16,000 cells of a view's first level. The plane's alpha says now which it is (`gCvA` in `index__FRAG`), and a cell between the two takes neither.

### 5.49 Ambient mode by hand (3.52, 2027-01-01)

**Why.** August: "In ambient mode, let's allow users to pause the earth's rotation, and to move the earth on its axis (but not to zoom in or out) - ensure we do not sacrifice smoothness".

- `turnGlobe()` in `ambient.html` keeps one speed for the turn and one for the tilt. A drag, the glide after it, the arrow keys, the globe's own pace and the pause all only change what that speed eases toward, so nothing starts or stops with a jerk.
- `handTo()`: the point of the ground that was taken hold of (`HAND.grip`, in the globe's own frame) stays under the pointer. One tilt (up to 77 degrees) and one turn bring it there; north stays up. Off the globe and near its edge the hand moves it by the pixel.
- The cap of 30 frames a second is lifted while the globe is held or glides (`handBusy()`), since a dragged globe at 30 trails the hand; undisturbed it is as before. On the Mac Studio at 2900 x 1500 points, two pixels each: 60 frames a second in a drag with time running, 95th percentile 17.5 ms, longest 41 ms.
- No zoom by wheel, pinch or key. A second finger lets go of the globe.

**Tried and left out: deep sea after the land in fast playback.** At 10 Myr/s close in, the card makes some 110 to 190 ground tiles a second and an age needs about 490, three quarters of them deep sea floor beside India. Making those last, or one level coarser, and laying the tiles at 80% of the screen were measured in about 190 runs. The sea turned visibly softer where it helped, and limited to the cases where it did no harm the gain was within the spread of the runs (India 1 s sooner for the second ground, the Atlantic nothing). Beginning earlier gained nothing either.

### 5.50 One coast at a time (3.53, 2027-01-02)

**Why.** In playback close in, a second coast stood beside the real one: a strip of old land or a turquoise line 55 to 130 km out at sea, in about a third of all moments over the Atlantic from 120 to 60 Ma.

- **Cause.** Ground made for an earlier age is carried along on its plate (§5.35). Where the sea has opened since, it still had its old shore. The test for that (`index__TFRAG`, `here`) compared only land with sea and came on between 1 and 6 Myr of age, so old shallows over deep water passed, and young ground was hardly tested.
- **Ground that has changed takes no part.** The broad tones of then and now (`low`, `lowN`) are both at hand in that pass. Their land share counts at once; at sea a change of color of 0.03 to 0.10 takes the ground away; on land a change in how much the tone is water (`wat()`) does. The change is the measure and not the age, so it sets in as the shore moves and nothing switches.
- **The pictures themselves** had a cut edge at 88 Ma, flat dark blue beside turquoise: where one of the two was land only the other was drawn, and right beside it half of the first one's shallows. At sea the picture with more land nearby (alpha of its third mip level) now leaves the place to the other one (`index__LFRAG`, `rA`, `rB`), from an eighth of the way to its own age on. `?gone=0` is without.
- **Price.** Fine detail in motion falls by up to 1.5% on land and 6 to 12% at sea, beside shores that move; at rest on a keyframe nothing changes. Sea clearly off in color against the pictures of the moment fell from 0.9 to 3.1% of the view to 0.1 to 1.0% (Atlantic, Tethys, India at 3 and 10 Myr/s).

### 5.51 Fjords, lakes and a clearer blue (3.54, 2027-01-02)

**Why.** The review of 3.53 set 24 views beside satellite pictures. Fjords were smooth hooks that crossed ridges, the sea was violet, lakes looked like drops of ink, and three places had ruler-straight edges.

- **Fjords stand in the carved valleys** (`index__FRAG`, DROWNED VALLEYS). Each place of carved ground knows its nearest river, how much water that carries and how high it lies above it. A valley is flooded up to a level that changes only over hundreds of km, where the guide (§5.17) and the climate allow: beds fall toward the sea, so with an even level every arm reaches it. The shore is a contour of the ground. `drownedKm()`, which drew courses of its own, is gone, and ground without cut valleys shows no fjords. `?drdbg=2` shows where they may stand. Kamchatka and Britain are left out by name for today.
- **Side arms** (`arms()` in `carve.js`, `armSeed` to `armPaint` in `carvegpu.js`). A tile's picture knows rivers of 1,500 km² and more, and a fjord coast has an arm in every valley. The alpha of its third plane, 255 until now, carries the distance to the lesser streams (60 km² and more). They are taken from the parent tile, since small streams are routed anew in every tile and arms broke off at the borders. `carvegpu_test.js` compares the two copies. `CARVE_V` is raised.
- **Small lakes** (`smallLakes()`). Where ice has scoured wet low ground, two grids of ponds and forked troughs lie along one direction that turns over hundreds of km. Today's ice reached farther than the old ages' rule, so the new grids are mostly today's; elsewhere lakes are as they were. At most 14 noise calls where there were 11. Today the grids stand on two shields only, round Hudson Bay and the Gulf of Bothnia, and they change at 0.78 Ma while they are dry, so no pond jumps. A pond narrower than a pixel is not drawn. A sand strand now rings a lake only in dry country, and in patches where it is warm.
- **The blue.** `oceanColour()` has six new blues at the same brightness, with less red. The world pictures still hold the violet ones, so `_seablue.glsl` turns them as they are read (`index__LFRAG`, `index__PFRAG`, `ambient__AFRAG`). When the pictures are baked again, `seaBlue()` has to go, or the tint is taken out twice.

- **The shelf edge.** In `oceanColour()` a cold shelf lightened from 1,500 m up and the darkening that balances it began at 700 m, which left a pale hem along every shelf. Both start together now. The world pictures keep the old hem until they are baked.
- **Straight edges.** 50 Ma, 71 E 20 S: the way of spreading is lost below a length of 0.25 in the age map, and ridge pieces turned to plain floor in one pixel; that length now goes along in the sand's slot and the pieces fade (`libFloor`, `sure`). 720 Ma, 13 W 4 N: the search for islets ends 25 km out, where one could still stand 3.6 km wide; they sink from 15 km on (`shoreRough`). 450 Ma, 180 W 62 S: near a pole the relief ring of one size copied a mountain front onto the plain; its size varies now, which softens the edge and does not remove it.

### 5.52 Mountains that branch, rivers that reach the sea (3.55, 2027-01-02)

Shaders (`index__FRAG`, and the blue correction gone from three others), `build_site.py`, and a bake of every world sheet. `carve.c`, `carve.js` and `carvegpu.js` are as they were.

- **The comb.** Ranges looked like combed wrinkles because every belt of every age got the grain of folds (§5.39), and each finer tile lifted the same stripes again. Agreement of ridge direction over 40 km (0 every way, 1 parallel), 3.54, 3.55 and Copernicus: Andes 0.33, 0.19, 0.22; Zagros 0.21, 0.37, 0.46; Appalachians 0.47, 0.50, 0.53; 50 Ma 0.44, 0.18. The spacing of ridges and the angle at which streams join do not tell a comb from a tree.
- **Where folds are** (`bed`, tile inputs). Full on the outer flank of a range with a basin within 200 km, full in an old belt worn low, in a stretch here and there elsewhere, and 0.14 of it otherwise.
- **Massifs** (`mas`). Without stripes the high young ranges were one even roughness, like cloth. Blocks of 15 and 30 km are lifted or worn down through the same channel `grn`, on tiles coarser than about 1 km a cell only: the finer ones inherit them, and a block lifted again stands off from a tile's rim, which cannot rise. Steepness over 20 km, metres per km: Andes 52 (real 37, 3.54 about 63), Himalaya 24 (real 31).
- **Rivers.** One colour on both sides of the shore (`riverWater`). Silt at sea is read upwind (`drift`), so a mouth has no ring, and ends with the coast distance at 32 km. A wide river grows from the size of the mapped line near it (`rivReach`), and a spur on a plain is tapered (`tip`). Cold plains get dark water and pale bars. `valley` and `basin` are watered ground under a dry sky; the Nile's delta is placed by name, today only. `afar` and `mid` keep great rivers visible from far off.
- **Tried and left out:** two rules that split a delta into channels (broken or curling branches: it needs connected channels in the map), black water for the Rio Negro (nothing the shader reads tells it from its neighbour), and a change of `carve.js` (it moved the numbers by 0.02).
- **The sheets** of all four widths are served from the map repository (`window.SHEET_ROOT`, `?sheetroot=`); this one keeps their manifests. A bake put 350 MB into the history here. `build_site.py --sheets-here` ships them along as before. Order of a release with new sheets: bake (`--width 8192 --lean --quality 78`, 13 minutes on the Mac Studio, then `build_minis.py`), push them to a branch there, merge that branch, wait until Pages serves it, then merge here. The names stay the same, so a page of the release before reads the new pictures in the meantime.

### 5.53 Seas that travel, and a picture that stays (3.56, 2027-01-02)

`app.js`, `_motion.glsl` and four shaders of the moving globe. No field, no sheet.

- **Seas travel** (`_shoreOf()`, `index__MVFRAG` passes 7 to 10, `mvOrder`, `shoreMix()`). A plain is all of one height, so between two keyframes it went under in one step: 45,000 km² in one frame near 72 Ma. Once a keyframe the card works out how far every place is from that age's shore (512 x 256, twelve passes). From the two distances comes the moment at which the shore passes a place, packed in whole twos of the way's third number. The largest such place from 75 to 70 Ma is 543 km² now; the sum of the largest jumps per quarter million years over the whole timeline fell from 17.9 to 4.7 million km². The largest left is 120,000 km² in a quarter million years, near 556 Ma. Cards without linear float textures keep the old way.
- **Ground beside a moved shore** keeps its own colour and grain, so risen land is sharp while time runs.
- **No black valleys** (`tileL.g`, `index__LFRAG`). A tile's light and shade are added to the world picture; taken from snow and laid on ground without snow they went below zero. They now shrink with the brightness of the ground as it is at that moment, down to 0.80 of the darker of the two.
- **The picture stays** (`_pyrStays()`, `_stayEnd()`, `A.stay`). Between two keyframes the resting globe is drawn from heights halfway between theirs, which is another picture than the one in motion. The carried ground now stays on top as long as the view stands still and is as fine as the view; the exact ground is made under it and rises once the view has moved and it is whole. `_page()` takes the pages of ground in view last.
- **Speed** at 5800x3000 on a quiet machine: as 3.55, 2.7 to 2.8 ms a frame.

### 5.54 Where sand and ice lie, and rivers that reach the sea (3.57, 2027-01-02)

`river_field.py`, `ice_field.py`, `cloud_seam.py`, `app.js`, `carve.js`, `index__FRAG`; new lines in the `_d` fields, a new ice map for today, new world sheets.

- **Sand.** Today's sand seas are 41 tilted bodies and the Dahna; older ones follow the climate rule, and no drainage line cuts through them. Quiet, dry ground rusts red.
- **Ice.** Mountain ice gathers in high basins and runs down the carved valleys; the edge of an ice sheet follows them. `ice_field.py --refresh-present` redraws today's glaciers in `phan_0000_i.webp`.
- **River outlets** are lines stored beside the river map (an `ARMS` chunk in each `*_d.webp`, written by `river_field.py --fields IN --out OUT`, 3,322 arms in 250 of 251 ages) and drawn after the carving (`riverArms()`, `tileArms()`, `joinArms()`, `drawArms()`), so a trunk upstream does not change when its mouth does. An arm that does not join both trunk and sea is not drawn. With the carving on the card, a worker of its own draws them.
- **The cloud picture** had a step at the date line, where two days of the satellite's pictures meet. `cloud_seam.py` levels it over 9 degrees.
- **Speed** as 3.56, 2.8 ms a frame.

## 6. Build and deploy

```bash
cd build
python check_shader.py && python build_site.py
```

then commit and push to `main`. GitHub Pages serves `main:/docs`.

**Editing the page.** The shaders are edited in `web/shaders/*.glsl`; `check_shader.py` validates them, counts the texture units each shader reads (16 is the hardware limit, §7.17) and writes `web/shaders.js`, which `index.html` loads in development and `build_site.py` inlines for the site — so a shader edit is `edit the .glsl → python check_shader.py → reload`. The two noise variants (`VN_OLD/VN_NEW`, `CN_OLD/CN_NEW`) live in `app.js` and are spliced in at run time where the sources carry `/*@vnoise*/` and `/*@cnoise*/`. The application is `web/app.js`, the styles `web/style.css`; `index.html` is markup only. The carving in `web/carve.js` has a compiled copy: after a change to `carve()` or `pack()`, change `build/carve.c` too and run `python build_carve_wasm.py` and `node carve_test.js` (§5.32).

**Hosting the textures off the repository** (WP-10, D4). `docs/fields` and `docs/sheets` are the repository's weight. `publish_assets.py --release TAG` uploads them to a GitHub release (or `--dir PATH` copies them into another Pages repository), and `build_site.py --field-base URL --sheet-base URL` publishes a site that fetches them from there, keeping only the manifests in `docs/`. Each base is the directory the files sit in; `?fieldbase=` and `?sheetbase=` on the page override them for a test. Whether to rewrite history so the old copies leave the repository is a separate decision.

`build_site.py` now **runs the validators first and refuses to publish if one moved backwards**. They are read-only and take a few seconds:

```bash
python audit_all.py           # all of them
python audit_all.py --quick   # skip the pyGPlates ones (~2 min)
```

| check | baseline | what it catches |
|---|---|---|
| `audit_cards` HIGH / MED | 0 / 0 | factual errors, unhedged contested claims, date drift, coverage gaps, anachronistic vocabulary |
| `audit_label_home` | 0 | a name standing on crust that is not its own, a sea on land or a land name in water without a stated reason, a name sliding against its plate, or an app that moves names again (3.24) |
| `audit_ground` | 0 | a keyframe of 150-1000 Ma with featureless shelf or plain over 0.4% of the globe: an elevation rebuilt without `ground.py` after it (3.27) |
| `audit_label_windows` | 2 | a label drawn when the entity it names did not exist |
| `audit_curated_biota` | 11 exceptions, 0 conflicts | a curated locality the province model would overwrite, or one whose flag disagrees with what it is |
| `audit_biota` — 14 hard checks | 0 each | per card-age: an organism outside its lifetime, off its crust, outside its own range within a region, under a drawing its classification contradicts, unregistered, or undrawn; a land card with fauna and no flora or the reverse; fewer than four organisms without a stated reason; a label with no home crust; a card missing; land life on ground the DEM draws as deep sea |
| `audit_biota` — parent-form drawings | 0, may only fall | a taxon drawn with its parent form's icon because its own has nothing to trace: 33 in 3.5, 0 since the last seventeen forms were drawn by hand (`fix_form_icons.HAND`) |
| `audit_label_plate` | 0 | a plate-tracked label whose coordinate is on a different continent from the one its text names — or, since 3.7, from the home crust the biota registry gives it (`biota.LABEL_HOME`), which needs no text: six palaeo-frame labels on modern land were riding the wrong continent |
| `build_site` fetch targets | refuses | every file the pages fetch by name, every script tag, and every per-keyframe field the app derives from the timeline (2,258 names), unless the entry declares it absent (`timeline[i].no`) |
| `climate_audit` | 1 (an INFO check that PASSES) | the GMST/CO₂/O₂ table against PhanDA and Krause |
| `ice_audit` | 0 of 25 outside range | drawn ice area against the literature, per keyframe |
| `regression_gate` | 0 true regressions | a feature the frame switch made worse |

The baselines are not all zero and should not be — two label windows are genuine open disagreements about when Gondwana and Kazakhstania become identifiable. The rule is that **none of them may move backwards**; when one legitimately improves, tighten the baseline in the same commit, so the ratchet turns one way only. `SKIP_AUDIT=1` overrides, deliberately awkwardly.

**Adding or correcting an organism.** Edit or add a batch in `build/taxa_src/` (one `E(...)` line per taxon; existing names are skipped, never overwritten), run it, then `python taxa_src/ranges_within_regions.py`, then:

```bash
python biota.py --check                       # schema, form-vs-classification, range-vs-PBDB
python biota.py --card "Lake Titicaca" 0 3    # compose one label at some ages, no rebuild
python build_silhouettes.py registry          # own silhouettes for new genus/species (network)
python -c "import build_webdata as b; b.build_life()"
python audit_biota.py -v                      # the gate, with detail
python verify_cards.py tag "Label@age" ...    # look at the cards -> build/verify/cards_tag.png
```

Common targeted rebuilds:

```bash
ONLY_AGE=300 python reskin_seafloor.py     # one keyframe, quick visual check
python reskin_seafloor.py                  # _e and _o for all 251 (~40 min)
python relief_deficit.py -j 4              # the relief deficit into B of every _f (~2 min); --stats, --calib
python bake_relief.py                      # the mountain relief into _e/_o, 55-1000 Ma + future (~25 min, 12 workers)
python rederive_fields.py                  # then everything derived from _e, with a census (~15 min)
python rebuild_future.py                   # the 50 future keyframes (~45 min); then their _d, _w, _f, _q, _x
python build_webdata.py                    # labels, timeline, boundaries, life
python build_foldphase.py -j               # fold coordinates for all 251 (~2 min on three cores)
python build_drainphase.py -j              # drainage coordinates for all 251 (~5 min on three cores)
python build_arc.py                        # the belt-type alpha of _t for all 251 (~1 s each); --stats 0 lists what it flags
python build_preframe.py                   # the Precambrian's own _v, _p and platerot rows from the craton poses (3.17); then rederive_fields.py --ages 545,...,995
python trench_field.py                     # the trench distance into the alpha of every Phanerozoic and future _f (~4 min; 3.17); --show AGE draws it
python coast_edge.py                       # the coast distance into the green of every _w (~2 min on 8 workers; 3.20), lossless, R and B untouched; bake_lakes and bake_present_lakes write it themselves. --show AGE draws what it smooths and protects, --stats measures
python drown_guide.py -j 4                 # the drowned valleys' guide into the alpha of every _w (~2 min on 4 workers; 3.22), RGB untouched; the lake bakes write it themselves; --check, --show AGE
python rain_soften.py                      # takes the boxes out of every shipped _r but the present's, once (web/rain_soft.json remembers; 3.23); bake_rain and build_fields.export() call it themselves
python build_seams.py                      # neighbour slot and seam distance into G and B of every _p (3.23), R untouched; after anything that rewrites _p
python reframe_plates.py                   # Merdith's Phanerozoic boundaries onto the terrain's frame (after build_plates_gplates.py, every time)
python pre_boundaries.py                   # the Precambrian overlay from the craton model (~3 min)
python build_orogen_atlas.py               # the sixteen atlas patches (~1 h) and web/atlas.webp
python emulate_fold.py 0 44 58 26 36 z.png  # draw the atlas at (φ, ψ) over a window, no browser
python inland_seas.py                      # floods the six inland seas into the shipped _e and _r, once (web/inland_seas.json remembers; 3.25), needs no data/; the full build calls it itself. Then rederive_fields.py --ages ..., inland_seas.py --settle OLD_FIELDS
python cimmeria.py                         # Cimmeria's ground, 245-180 Ma, into the shipped _e and _r, once (web/cimmeria.json remembers; 3.26, §5.21). Then rederive_fields.py --ages ..., cimmeria.py --settle OLD_FIELDS
python tibet.py                            # Tibet as a plateau, 15-40 Ma, once per file (web/tibet.json)
python ice_field.py --part 0/3             # the ice maps _i (shares run in parallel); then refresh_manifest.py
python build_icefront.py                   # after ice_field.py: icefront.webp and .json, the travelling ice edge
python ice_atlas.py --fetch                # the sixteen pieces of real ice; without --fetch, from the cache
python close_atlas.py --fetch              # thirty-six pieces of 31 km at 60 m for the closest levels (3.46); without --fetch, from the cache
python dry_basins.py                       # today's dry ground below sea level, into phan_0000_w
python ground.py                           # coasts, shelves and plains the source left blank, 150-1000 Ma, into the shipped _e, once and last (web/ground.json remembers; 3.27, §5.22). Then rederive_fields.py --ages ...
python warm_rain.py                        # rain for warm poles and the future's middle latitudes, into the shipped _r, once (build/warm_rain.json; 3.29, §5.24)
python map_seams.py                        # the date line and the poles, into the shipped _e, once, after ground.py (build/map_seams.json; 3.29); --part k/n then --join
python old_floor.py                        # the deep sea of 180-1000 Ma, into the shipped _e, once (3.29); --part k/n then --join, --check
python flat_plates.py                      # drowned blocks the source left at one depth, 25-1000 Ma, into the shipped _e, once (3.29); --part k/n then --join, --check
python storm_atlas.py                      # web/imagery/storms.webp and .json from the cached GOES crops; --fetch reads the crops first (3.30)
python future_ground.py                    # coasts, swells and lowlands of the 50 future keyframes, into the shipped _e, once (3.29)
python river_field.py --part 0/3           # the rivers, into the alpha of every _d; after rederive_fields.py, which writes _d without them (~8 s each; 3.29)
python bake_sheets.py                      # world sheets for all 251 (needs a GPU; §5.9)
python bake_sheets.py --width 2048         # the lean set the ambient build runs on, into web/sheets2048 (the folder follows the width since 3.20, §7.79)
```

`stamp_data_version.py` bumps `DATA_V` in `app.js` **before** the page is assembled. This is not optional: Pages serves the JSON with `max-age=600` and an ETag, and a returning viewer can sit on a cached copy well past that window. The failure is silent — the app runs perfectly and shows yesterday's data. It has happened three times, on `labels.json`, `plates_time.json` and `life.json`, and each time it looked like the deploy had never landed.

Verify the live `DATA_V` after every push.

### 5.37 The machine is measured, and an age is begun once (3.41.1, 2026-12-31)

**Why.** August tried the page on two Macs. On an M3 Pro it was fine; on an M5 Max, a faster machine, fine detail took very long to come and then came only in regions. The M5 Max could not be reached, so the cause there is inferred: what follows was reproduced on a Mac Studio by giving the page other machines' answers.

**What a browser says about a machine.** Workers, tiles held and the finest level all followed `hardwareConcurrency` and `deviceMemory`. A browser that guards privacy reports two cores and little memory on any machine. With two reported, a Mac Studio cut its ground with one worker, one level coarser, held 300 tiles in place of 1,600, so almost nothing outside the view, and a view at 100 Ma took 5 to 8 s where it takes 2 to 3. Now `MACHINE` reads the graphics card's name (an Apple M chip has at least 8 cores and 8 GB); where that says nothing, `_cardProbe()` times the terrain shader; and at a report of 8 cores or fewer `_poolCount()` counts the cores by work: one worker does a sum alone, then twelve do it at once. With cores and name both hidden the same view takes 3 s.

**An age is begun once.** `pyrKey()` holds the flags of the small-field stack, which fills file by file, so each of `_t _f _q _x` that landed made every tile out of date: up to five starts an age. `pairWhole()` holds the start until they are here, 2.5 s at most.

**A slow line.** The broker gave a file fifteen seconds in all; now fifteen without a byte. Neighbouring ages wait until the pair on screen has its files, and the small sheets come one at a time until then.

**The speed report.** `?perf=1` shows, and copies on a click, the machine as reported and as found, the workers, the ground still to come, how often it was begun, and the network. Ask for it first when one machine is slow and another is not.

### 5.38 Measured colour, a real sea floor, lakes of many kinds (3.42, 2026-12-31)

First of five releases from the thirteen-item list toward Google Earth (items 1, 2 and 9).

**Colour is read, no longer chosen.** Over the same ground our land was darker and narrower in colour than Google Earth's: the eastern Sahara's median brightness 62 of 100 against 81. `build/ground_color.npz` holds 2,674 squares of 28 km in 179 places, each with our map's warmth and plant cover and the satellite's colour (ESA WorldCover's Sentinel-2 mean, through a curve that takes it to Google's picture). `build/ground_color.py` fits a table of six temperatures by seven covers to it, 68 to 76 % of the variance, and writes it into `FRAG` and `GRFRAG` as `GT`; `groundMean()` reads it. Our own colour's mean for such ground is taken out to the power 0.4, so what is left is how a place differs from its kind. Every age uses it, since it asks for warmth and cover, never for a place. The haze over land went from 0.055 to 0.034 and the sun's glint on the sea to a tenth.

**The sea has its own ramp** (`oceanColour()`, under `uFloor.y`): one blue read off Google's pictures at known depths, pale on the shelf, near black in the trenches; greyer on a cold shelf; dark green in closed bays; green everywhere before the seas turned blue (`uSeaTint`).

**The floor.** `build/sea_floor.py` turns the GEBCO 2024 grid into slopes to the east and north, with everything wider than 60 km taken out because our height maps hold that: `floor_e/_n.webp` at 4.9 km for the globe, and `web/floor/`, 124 sheets at one minute (1.8 km, 40 MB in all) fetched as the view nears them. They are laid where that crust is at the age on screen, as long as it exists (`_o` holds its age). Floor that has since gone down a trench gets pieces of real floor from `floorlib.webp` by kind: abyssal hills along the ridge, seamounts, fracture zones along the spreading direction, canyons on the shelf edge. All of it is made in the ground tiles (`GRFRAG`, `seaFloor()`), so it costs nothing in a frame.

**Lakes.** Colour follows climate and setting, with two numbers of the lake's own: clear navy, jade from rock flour near ice, tan with silt, turquoise, algae, black, and salt pans with a white rim. `smallLakes()` adds one possible lake for each 26 km of crust where the climate and ground allow it (scoured cold plains, mountain hollows, dry pans, a few round craters); they show in close views.

*(Until 3.45, which baked the sheets anew and removed this.)* **The sheets are recoloured on the way.** The world sheets still hold the look of 3.39. `_newlook.glsl` turns their colours into the new ones (a quadratic fit over sheet and tile pairs, 11 of 255 left over at sea, 17 on land) in `LFRAG` and `AFRAG`. **When the sheets are baked again in the new look, remove `_newlook.glsl` and `uOld`,** or everything is converted twice.

**Cost, on a Mac Studio at 2900x1500.** A pan across the Atlantic took 19 to 24 ms in the middle frame with 3.41.1 and 21 to 26 ms now; 95 % of frames were under 26 to 33 ms then and under 31 to 35 ms now.

#### 5.38b Smooth again (3.42.1, 2026-12-31)

August found 3.42 slower everywhere: land popping while time runs, clouds fading in and out, and an M5 Max that still took minutes. Measured on a Mac Studio at 2900x1500 points, two pixels a point, in a page that had been in use for a while.

- **Playback.** The frame at 300 and 450 Ma took 96 to 107 ms and takes 22 to 24. The tiles of up to five ages were drawn over each other although the newer covered the older: `_tileOver()` finds, for each older tile, whether newer ground lies whole over all of it, and `_oldRefs()` leaves it out.
- **Memory.** Cut tiles kept their 3.4 MB parcel until they were drawn, without a limit, and a slow card let them pile up past 1 GB. A cut tile keeps 1.2 MB, parcels are 2.2 MB, and `_afloat()` limits how many are out.
- **The sea floor's finer sheets** no longer hold a tile back while anything moves. Open sea is drawn at once and once more when they are here.
- **Clouds** keep their strength when the ground changes how it is drawn, and ease to the weather of a new age over half a second (`skyStep()`, SKYFRAG `uPass` 2). They are drawn the same way moving and at rest.
- **The slider.** A strong card keeps 90 of the small pictures unpacked, forty keyframes either way, so a pull finds each age it passes (`miniAhead()`). Older ground fades out between 60 and 140 Myr of difference; it used to be 150 to 600, and today's Great Lakes stood in Pangaea for seconds after a jump.
- **No WebAssembly.** The M5 Max's Chrome reports `typeof WebAssembly` as undefined, which is what a policy or a lockdown mode that switches the compiler off looks like, and one tile then takes a worker about ten seconds. `_pyr.slow` (no WebAssembly, or tiles that measure slower than 1.5 s; `?slow=1` to see it) draws every tile at once without its cut valleys and lets half the workers cut on while the view rests; the finished tile fades in over the plain one. In a test with WebAssembly removed and three seconds added to each tile, a new close view was whole after 1.8 s.
- **Round patches.** At 242 Ma the flat interior of North America wore brown discs 150 to 300 km wide. Two causes: the bare world's granite domes shone evenly through half-grown forest, and the pieces of real ground, round and 90 km wide, chose between forest and stone a piece at a time. Bare soil under thin forest is now ragged and lies more on high ground; each pixel takes its share of forest and stone by its own colour (`mp` in GRFRAG); and the kinds of stone are brought closer to their common mean, which took the same discs off the Sahara.

---

**3.42.2, no bare squares.** Close views could show square patches in a flat pale or grey colour, with no valleys on them. They were tiles of the finest level drawn after their parent's ground had been let go (7.136). `_deepRoom()` gives up only a parent that nothing in this pass needs, `_pageFree()` leaves those parents their pages, and `_batchRun()` sends a land tile without ground back to wait. Where the workers fail altogether, ground is drawn uncut but in its own colours.

### 5.39 Mountains with a grain, river country, flat land (3.43, 2026-12-31)

Second of five releases from the list toward Google Earth (items 3, 4 and 6).

**The crust remembers.** `_t` knows only the squeeze of its own keyframe, so the Appalachians of today, folded 300 Myr ago, had no grain at all. `build/belt_memory.py` carries every cell of an age back on its plate through all older keyframes and writes down what happened to it there: how strong the folding still is (it fades over 420 Myr), which way it runs, and how far the cell is flat-lying layered rock, which is country that lay long under a shallow sea. The result is the eleventh field, `_b`, for all 251 ages (11 MB). Where the direction swings from cell to cell the memory is weakened (7.138).

**Ridges and steps are cut, so water runs round them.** In `carve.js` (and `carve.c`, line for line) folded ground is made of hard and soft bands along the remembered axis: hard bands stand up to 170 m proud and wear a tenth as fast. After the rivers have cut, layered rock is let down in steps of about 170 m (`ter`), never below its river.

**Flat land is flat.** Relief within 5 km followed the height of the 10 km map everywhere. It is now held to 18 % where that map itself is level over 25 km and let go over the next steps. High plateaus behind a range get the relief of their own surface and not of their 4,500 m. Medians within 5 km, ours against Copernicus heights: Mississippi 5 m / 3, West Siberia 2 / 2, Amazon 2 / 3, Zagros 81 / 86, Himalaya 70 / 89, Appalachians 61 / 48, Tibet 68 / 51. The Altiplano was still 80 / 34 before folds on high plateaus were cut to less than half, and has not been measured since.

**River country** (FRAG, "RIVER COUNTRY"). Up to 27 km on either side of a mapped river, where the land is flat: paler levees along the bank, darker back swamps, scroll bars and cut-off bends that follow the distance from the river, pale braided threads where little grows or a range stands behind, and tidal creeks near the sea. They taper out before the river map ends.

**Rock you can see.** Layered rock shows its beds as colour bands along the contours, high dry plateaus are pale, and a few low country rocks stand out as small bare domes. Rock types proper come in 3.44.

**Sand no longer lies on a plate seam.** A piece of ground is drawn from the two plates that weigh most there. Where three meet, the pair changes along a straight line, and a sand sea laid across it had square corners (50 and 60 Ma, since long before this release). Sand now thins out where the two weigh about the same.

**A grid of dots, gone.** While time ran, land that was being crushed or drawn out came apart into a regular grid of dots, most plainly India from 55 to 40 Ma. Two causes. `mvRead()` told two plates apart by a fixed 76 km, which the far corner of a cell of the map reaches as soon as the ground is stretched by 1.4; the limit now follows the map's own spacing. And each pixel judged from its neighbours whether its ground was too far gone to show, so the verdict changed inside every cell; the corners of the tile's mesh judge it now (`keptAt()` in TVERT), and it runs smoothly between them. 3.42.2 has the same dots.

**Speed,** Mac Studio at 2900x1500, against 3.42.2 in the same session: playback at 300 Ma 22 to 25 ms a frame in the middle (25 to 26 before), at 450 Ma 23 to 25 (24), from 60 Ma 22 to 28 (23); close views fill in 4.6 to 12 s for both, within 5 %, and the first view of a mountain range takes longest.

## 7. Traps

### 7.1 Shader traps — the black globe

Run `check_shader.py` before any shader edit ships. It catches every failure mode that has actually occurred here, all of which present identically: the page loads, the panels and labels render, the console says nothing useful, and the globe is simply black.

- **A backtick anywhere in shader source**, including inside a comment. It closes the JS template literal. This has happened three times.
- **GLSL reserved words as variable names** — `patch`, `flat`, `sample`. The compiler says `'flat' : syntax error` and nothing else.
- **Use before declaration** inside `main()`.
- **A function called above its definition.** GLSL has no hoisting; `basinEnv()` calling `vnoise3()` from above the injected definition cost a full render sweep (2026-09-02). The check knows where the noise variants land.
- **Duplicate declaration at the same scope**, and unbalanced comments or braces.

Chain it: `python check_shader.py && <rebuild>`, so a bad shader blocks the build.


**Occurrence five, 2026-07-28.** Writing `` `rwt` `` -- prose backticks around an identifier -- inside a shader comment. Ten of them in one comment block. `check_shader.py` caught it immediately and named it; without that the globe goes black and the cause is three edits back. The rule has no exceptions: **no backtick ever appears between the FRAG backticks**, not even quoting a variable name.
### 7.2 Quantisation

An 8-bit channel whose quantisation step is coarser than a texel does not read as a slightly rough field — it reads as a **staircase of flat terraces**, and anything periodic keyed to it draws the terrace *contours*. This produced a right-angled circuit-board maze across the ocean.

Two lessons, both learned the expensive way:

- **Never treat categorical IDs as a continuous field.** Blurring a segment-ID raster and taking its gradient scales the signal by the arbitrary difference in *label number*: a 1↔2 boundary comes out 40× fainter than a 1↔41 one.
- **A distance transform is not a shape until it is band-limited.** Raw EDT level sets follow the pixel lattice, so they draw right angles. Smooth before using them as geometry.

The same thing happens to the **elevation** field, and for longer it was blamed on the fabric. Measured on the shipped `_e`: only 27 of 256 levels are used below 3.5 km and **75% of adjacent abyssal cells are identical**, so the abyss is a staircase of terraces averaging four texels wide, and the hillshade draws their *contours* — closed loops following the level sets of a smooth field. That is the "marbling" several rounds of fabric tuning chased, and no fabric parameter could have reached it.

**Dithering at encode does not work**: measured, WebP's lossy path destroys ±½-LSB noise of every kind (white, blue, TPDF) and re-terraces on decode, at identical file size.

What does work is that the artefact is **exactly characterised**, so it can be undone at read time. Quantisation error is bounded by half a level per sample, hence one level per *difference*, and one level here is a known function of depth (`dz/dlevel = 2·|d|·Z_RANGE·2/255`, about 89 m at 4 km and 109 m at 6 km). Soft-threshold the residual between a narrow and a wide gradient at one level — the standard shrinkage rule, but with an exact noise bound rather than an estimated one — and the staircase goes completely.

The corollary matters more than the fix: **shrinkage lets the smoothing window get wider, not narrower.** The old mitigation blended 40% of a 2.9-texel gradient and was capped there because widening it erased fracture zones. Under shrinkage the test is amplitude, not scale, so an 8-texel window is safe — and *better*, because a wider window makes a terrace's contribution to the regional slope smaller, so the residual at a terrace edge lands closer to exactly one level and is removed more completely, while a fracture zone (a symmetric trough the wide window reads as no slope at all) keeps nearly its whole sharp gradient.

### 7.3 The precision budget

Extra precision beyond 8 bits forces `_o` to lossless WebP, because every scheme's extra channel is a sawtooth and lossy compression destroys it. Measured over 251 keyframes at 2048×1024:

| encoding | total |
|---|---|
| hi/lo 16-bit split, lossless RGBA | 320 MB |
| long-period sawtooth (4°), lossless RGBA | 224 MB |
| lossless RGB, *no* extra precision at all | 124 MB |
| **what ships today (lossy RGB)** | **23 MB** |

All six field types together are 94 MB. **Do not re-attempt the 16-bit ship without new information.**

The answer instead is **companding**: ship `log(1 + d/2.5)` rather than a linear ramp. Free, and it moves the quantisation step to **0.030° at the ridge axis — 3.4 km, which is abyssal-hill spacing** — widening to ~1° far out. That gradient is the physics, not a compromise: fabric is cut at the axis and buried by sediment with age.

Full scale is **52° of spreading**, not 75. That was the right number when the coordinate was distance (the far side of Panthalassa); it is wrong now it is age, because ocean crust does not survive past ~190 Myr and 190 Myr at 30 km/Myr is 51.3°. Two other constants were pinned to the old range — the `crustAge` normalisation and `ACR`, the radians-to-coordinate factor both domain stretches are built on — and would have silently rescaled the entire fabric.

Corollary that governs the shader: **key every periodic term to the companded coordinate, never the decoded distance.** A quantisation level then advances the phase by a fixed fraction of a cycle everywhere. Only terms that must match a true spatial rate use decoded degrees, and those must be faded out past ~30° where a level spans several noise periods.

### 7.4 Two systems texturing one surface

When detail looks *wrong* rather than *absent* — "mottled", "busy", "not quite combed" — check whether two systems are texturing the same surface. `elevDetail()` was laying isotropic 24 km blobs on the abyss **in the elevation**, where they drive the primary normal, so they beat the anisotropic fabric that only perturbs the normal afterwards. No parameter tuning could have fixed it.

It has now happened three times, and the pattern in the *fix* is as instructive as the pattern in the fault:

| the two systems | the tell | why the first fade was wrong |
|---|---|---|
| `elevDetail`'s 24 km octave vs the abyssal fabric | mottling across the combing | faded on **depth** (1800–3400 m), so it stood at full strength on ridge flanks and upper slopes — 15% of the sea floor and the most conspicuous 15%. The reason to fade was never depth: it is that below the shelf break the ocean-structure system *owns* the 5–30 km band. Fade on the shelf break. |
| the sea surface's sun glint vs the sea floor | pale blue-white speckle over open ocean (measured: 892 blobs above L=115 in one frame, at exactly base + spec + glint) | the specular normal was built from `nrm`, which by that point carries the whole abyssal-hill fabric — so a ridge four kilometres down lit a highlight on the water above it. **A sea surface is flat no matter what the bathymetry does under it.** |
| the surface's own brightness ripple (11 km) vs the fabric | fine grit over the abyss | full strength everywhere; now a quarter of it over deep water, where there is most sea floor to see and least reason to look at the water |

**Give each system a band, and fade the others out of it by the variable that says whose band it is** — not by whichever variable happens to correlate.

### 7.5 A coordinate-keyed periodic term drifts in wavelength

Keying the fault set to the companded age coordinate solves terracing and creates a worse problem, because the companding is by construction non-linear. `phA = crustCo·40` has a spacing of `40/((D0+d)·K)` cycles per degree — **21 km at the axis, 90 km at ten degrees out, 190 km at twenty**. Abyssal hills are 2–8 km. Past a few degrees this had stopped being a fault set and become a system of enormous wandering ridges, and *that* — isolated by switching it off at globe zoom — is the squiggle maze read as "marbling" for several rounds. It is not a modulation-index problem out there; the carrier itself is wrong by an order of magnitude.

The shipped coordinate cannot carry a uniform fine fabric to the far field, and no cap fixes that: keyed to the companded coordinate the wavelength drifts, keyed to true distance one 8-bit level is 0.66° out there — nearly four wavelengths — and it terraces. So the far field's fabric has to come from **position**, whose scale is whatever we choose, uniformly, everywhere; all the shipped field supplies is the *direction*, which is smooth and well-resolved and exactly what it is good at. Periodic sets are kept only where the coordinate genuinely resolves them, within a few degrees of the axis, which is also the only place real scarps are unmantled and sharp.

### 7.6 A resolution change is not one constant

Doubling the elevation grid to 2048×4096 in July 2026 touched about fifteen constants across three files, and the failure mode is that most of them look fine when you skip them.

**Filter radii are in cells, so they encode either a width in the WORLD or a limit of the RASTER, and only you know which.** Every filter in `seafloor.py` is the first kind — a fracture zone is 0.26°, a turbidite apron 5°, a continent more than 3° across — so all of them had to double. `render.smooth_bathymetry` is the second kind, band-limiting to what the grid can hold, so it correctly stays put and its footprint halves in angle (5 cells is 49 km at 9.8 km cells against 137 km at 19.5 — and the 90 km of bathymetry that buys back is the point of the exercise).

**The gradient baseline should NOT follow the grid**, which is the counter-intuitive one. The tempting move is to halve `da` and "use" the new resolution; measured, it makes the sea floor worse. Quantisation error is bounded per *sample*, so it does not shrink when the baseline does, while the true relief across the baseline does: abyssal slopes run 2–5 m/km, so over 35 km a real difference is 75–180 m against an 89 m quantum, and over 23 km it is 50–120 m — which the shrinkage then discards as encoding noise. The rendered abyss went flat while the field itself carried *more* at every band (10–30 km: 61 m against 41; 30–80 km: 154 against 87).

**And `gE` is metres, not a slope.** The effective vertical exaggeration is `(2·da in metres)/vex`, so `da` and `vex` are only meaningful together — as are every other constant compared against a gradient (the shrinkage's steep-slope guard, the fabric's flat-ground gate, the canyon's tilt gate). Change one, change all five.

The models that write *into* the grid are a separate question and were deliberately left: `_ridge_geometry` at 1024×2048 and `oceanage` at 512×1024 are smooth fields that get upsampled, and raising `oceanage` costs 64 s a keyframe against 0.5 (it scales badly), which is 4½ hours for structure that is smooth between its samples anyway.

### 7.7 Vertical exaggeration is not one number

`nrm = normalize(vec3(-gE, gN, 300))` with `gE` in metres over a 1.8-texel baseline is a **59× vertical exaggeration**. On land that is right and always has been — it is what gives a mountain belt its bite at global zoom. Under water it is far too much, and measurably so: simulating that gradient on the shipped field gives a median submarine tilt of **27.6°** and a p90 of **53.5°** on ground whose true slopes are a fraction of a degree. Every under-resolved one-texel step becomes a hard facet, and together they are the granular black hatch that outlined every rise, arc and margin.

Two things follow. First, the sea floor takes its own scale (780, about 23×) — trenches stay legible at 78° while texel-scale noise drops from 27° to 11°. Second, **60% of that content is not quantisation**: it survives shrinkage because a 20 km grid genuinely cannot describe a continental slope, and delivers it as a staircase. Where the *wide* gradient is already large, the regional slope is the trustworthy description and the texel-scale departure from it is sampling noise; where the wide gradient is small, a large residual is a real narrow feature. Scaling the residual by the wide gradient separates the two cases without a global flattening.

### 7.8 Anisotropy on a sphere

Elongating noise by compressing the domain along a tangent direction **does not work on a sphere, at any amplitude**. Compressing along `t` means subtracting `t·dot(P·F, t)`, and `dot(P, t)` is identically zero because a tangent is perpendicular to the radius — and its derivative is zero too, since moving along `t` tilts `t` inward at exactly the rate that restores the term. That curvature identity is why an early attempt at domain-stretched lineation came out as isotropic crumple.

Elongation has to come from a scalar field that genuinely varies across the axis (the shipped coordinate), or from smearing along the axis. Both are used, each where it is the better tool.

### 7.9 Never ring-average at the poles

Clamping the sampling radius near the pole makes every pixel poleward of ~88° share one ring value — a uniform disc — and where that ring crosses land it paints polar *ocean* as land. Pole handling is instead: an on-sphere disc filter inside the cap, plain tangent-frame differences outside, both in the east/north basis, with the field band-limited per row in the pipeline (`polar_lowpass`).

---

### 7.10 A guard inside a bare `except` is not a guard

`regression_gate.py` mirrors the build's own rule for which labels get plate-tracked, including "the coordinate must be land today". It was written as:

```python
try:
    z = present(lon, lat)
    if z is None or z < 0:
        return False
except Exception:
    pass
```

`build_webdata._present_elevation()` takes **no arguments** — it returns the raster, and the lookup is a separate function. So every call raised `TypeError` straight into `except: pass`, the guard passed everything, and the gate scored 35 labels the build never tracks. That is what produced the headline "7 true regressions": five of the seven — Gulf of California, Red Sea Rift, Newark Rift Valleys, West Antarctic Rift, Kerguelen — are authored at coordinates that are *water today*, so the build leaves them to `snapLabel` under **both** frames. A frame switch cannot regress a feature it never touches.

With the guard actually working: 124 features scored, 54 improved, 67 unchanged, **3 down by ≤0.08, none true**.

Two rules out of it, and the second is the general one:

- **A `try/except` around a guard inverts it.** The failure mode of a check that throws is *silence*, and silence reads as "passed". If the guard cannot run, that is a reason to stop, not to continue — the gate now raises rather than reporting numbers it cannot stand behind.
- **When an audit disagrees with the app, check the audit first.** Seven times out of seven in this project the error has been in the measuring instrument. Two of the seven were found by the audits' own selftests; this one needed the app's answer and the audit's answer to be put side by side.

### 7.11 Two ways a long build silently does not run

Both cost time in July 2026, on the same afternoon, and both look identical from outside: the command returns, nothing is obviously wrong, and the files never change.

- **A process backgrounded with `&` dies when its shell call ends** — `nohup` does not save it. A 50-keyframe rebuild launched this way printed its first line and was gone; the same command in a properly detached background task ran for two hours. The tell is a log that stops after one line.
- **Waiting on a pattern matches the waiter.** `pgrep -f build_fields.py` matching itself is the known form, and bracketing the first character (`[b]uild_fields.py`) fixes exactly that one case and no other: a *second* waiter watching the same string still matches the first. `until ! ps -eo command | grep -q "[r]eskin_seafloor.py"` can therefore never exit, because its own command line contains the pattern. **Wait on a PID** — `until ! kill -0 "$PID"` — which cannot match anything but the process itself.
- **A chained waiter must run the next job in its own foreground.** A waiter that ends `… & echo $!` loses the child the moment the waiter's shell exits, so the second job never starts and nothing says so.
- **Two full-resolution rebuilds in parallel is slower than one after the other.** They write disjoint files and use disjoint `oceanage` cache entries, so nothing collides and it looks free. It is not: one pass holds ~1 GB and the future builder ~2.2, which pinned swap at 3.5 GB of 4 and took throughput from 20 s a keyframe to 60. **Check `sysctl vm.swapusage` and RSS, not just file collisions.**

All four fail the same way — the command returns, nothing errors, the files never change. On any long build, confirm the job is alive and producing output before leaving it, and prefer serial-and-verified to parallel-and-assumed.

### 7.12 A rule with two branches has a blind spot where they meet

`build_labels()` decides what to do with a coordinate by asking one question: **is it land today?** Land means a present-day position, so plate-track it. Water means the coordinate was authored in its own era's reconstruction frame — Gondwana at 30E 40S, Avalonia in the South Atlantic — so leave it where it is. Both branches are right, and §9 lists the four labels the water branch correctly declines to track.

The blind spot is the case the question cannot see: **a palaeo coordinate that happens to fall on modern land.** It takes the present-day branch and is tracked, silently, on whatever continent now occupies that spot. Nothing errors. The label still draws, still moves, still looks entirely plausible — it is simply riding the wrong continent, and no amount of staring at the globe will show you which one.

Found by machine, eleven of them, after the Newark Rift Valleys had been found by hand:

- **All four of Sloss's cratonic sequences** — the Sauk, Tippecanoe, Kaskaskia and Absaroka seas, the great floodings of *Laurentia* — were authored in the Caribbean and at the mouth of the Amazon. All four rode South America and were carried to 67°S while the continent they flooded sat on the equator.
- **Laurentia** itself, at its Ordovician equatorial position, lands in Guyana. The label for North America's craton rode South America.
- **Catskill Delta** → Brazil · **Variscan Belt** → the Sahara · **Caledonides** → Western Sahara · **Muschelkalk Sea** → Libya · **Sveconorwegian Belt** → Algeria.

The general lesson: when a rule branches on a property that is only a *proxy* for what you actually mean, enumerate the cases where the proxy and the meaning come apart, and write a check for them. Here the check is `build/audit_label_plate.py` — it cross-references every tracked label's plate id against the continents its own name and description commit it to, with fourteen genuinely trans-continental features (Laurasia, Beringia, Wallacea, the Central Pangaean Mountains) listed as exemptions with a reason each. It is registered in `audit_all.py`, so the class stays closed rather than being closed once.

### 7.13 The artefact was in the codec, not the model

A stair-step pattern crossed the sea floor at zoom, worst on smooth abyssal plain and along shelf edges. Four rounds of sea-floor work had already gone into procedural fabric, the depth law and the dequantisation window, so the reflex was to look there again. It was none of them.

**WebP's lossy path transforms in 4x4 blocks and quantises each block's DC level on its own.** The abyss is smooth, low-contrast, and uses only ~27 of the 256 encoded levels below 3.5 km, so neighbouring blocks land on DIFFERENT levels and the decoded field carries a four-pixel grid of one-level steps that was never in the data. The shader then DIFFERENTIATES elevation to light it, and one level at abyssal depth is a 19-degree normal tilt (section 2.4) -- so every block edge is drawn as a facet.

Measured as excess gradient energy at exactly the four-pixel period, on the float array before it is ever saved:

| | Precambrian | present day |
|---|---|---|
| the array itself | 0.4x | 0.0x |
| WebP q94, what we shipped | **29.5x** | **37.8x** |
| AVIF q90 | 2.3x | 15.8x |
| WebP lossless | 0.4x | 0.0x |

Elevation ships as **AVIF** now. AV1's larger transforms and better prediction of smooth gradients cut the artefact 2.4-13x, the files come out *smaller* (0.95x overall), mean error drops, and it decodes at the same speed -- 3.3 ms against WebP's 3.6 on a 4096x2048 frame, measured in the browser, so fetch-on-demand scrubbing is unaffected. Lossless WebP takes it to zero but costs 3.7x the bytes. On the shipped set the block-edge excess step fell from **9.3 m to 3.0 m**, under the ~89 m quantisation level the shader already shrinks away.

Three hypotheses were tested and disproved first -- crustal-age quantisation, the new GDH1 depth law, and dithering before quantisation -- and two A/B runs were invalid because they re-encoded an ALREADY-DAMAGED file, which faithfully reproduces the artefact and looks like a null result. When A/B-ing a codec, always start from the array, never from the shipped file.

### 7.14 A rank statistic is shaped like the stencil it is computed on

`shelfHi` and `prom` decided whether there is a shelf above this slope, and how high the ground stands against its surroundings. Both were RANK statistics -- second highest and second lowest -- over four elevation taps due N/S/E/W at a fixed 16-texel radius.

A rank statistic is **not a smooth function of position**: it switches which sample it is reading. Its contours therefore take the shape of the stencil, and with the taps on a cross that shape is a cross -- so a margin running diagonally came out as a flight of stairs with square 90-degree corners a tap-radius (about 1.4 degrees) on a side, and the same steps appeared in the abyssal shading through `prom`.

It is the stencil, not the data. Two offline checks settle that: thresholding the shipped field directly gives a smooth curved coastline and shelf contour, and dropping the tap radius from 16 texels to 4 turns the same boundary on the same field from right angles back into curves. Note this is a SEPARATE artefact from 7.13 -- that one is four pixels wide and comes from the codec, this is tens of pixels and comes from the shader. Fixing the first did not touch the second, and it is worth measuring the step size before assuming one cause.

**Two plausible fixes were tried and both failed**, which is the part worth keeping:

- **Spinning the cross** by a smooth noise field, so no contour can follow a texel row. It replaces the staircase with a RAGGED edge. Randomising a stencil does not smooth it -- it makes the boundary wander at random, and on the continental slope that read as visibly jagged. Shipped briefly and reverted.
- **A rank statistic over eight taps** instead of four. It trades square steps for octagonal ones, which is exactly what it should do and is not what was wanted.

What works is to **stop ranking**. Eight taps on a ring, combined by one step of iteratively-reweighted least squares: take the plain mean, re-weight each tap by `1/(1+((t-m)/900)^2)`, take the weighted mean. That is smooth in all eight inputs, so its contours are smooth, while a lone outlier still loses its vote -- a seamount 3.5 km above the plain around it keeps about a sixteenth. Verified on synthetics against the old cross: an isolated seamount leaves the shelf gate at **0.0%** under both and a broad margin fires it over **50.0%** under both, so the four-dot fix this replaces is fully preserved.

`shelfHi` is that robust mean **plus 900 m**, and the offset is calibrated rather than guessed: a mean sits lower than a second-highest, and +900 is what makes the gate fire over the same 7.7% of sea floor it did before, measured on the shipped field. That is what keeps the shelf and canyon detail as broad as it was. `prom` keeps its distribution too -- standard deviation 298.4 m before, 298.3 after.

The wide gradient stays on the two cardinal pairs: a central difference is a smooth linear operator and never had this problem.

### 7.15 One control for two quantities means neither can be right

`handoff_blend` cross-fades the real 540 Ma DEM into the generated Precambrian world, and a single `wq` drove both what the ground looks like and how much of it is land. Those want opposite ramps:

- The 540 Ma DEM is a snapshot of one instant. Held at two-thirds weight 20 Myr away, it put **-3640 m of ocean** under Siberia's label, which by then had moved with its plate -- so a continent appeared to swim across the sea and its name swam with it. That wants a SHORT ramp.
- Land fraction wants a LONG one. Shortening the single ramp to 20 Myr sent land 18.5% -> 28.6% -> back to 24.1%, which is the same "continents flood then a continent arises" artefact this function was written to kill, running backwards.

Split them: geometry on 20 Myr, land fraction on 110 Myr, with the re-levelling shim now running at `wq >= 1` too (returning `B` early is what made the land curve step). Both come right at once -- land rises 18.5 -> 24.4% monotonically and both labels sit on land at every age.

Two related traps came out of the same hunt. **A label's track is not linear in time**: Siberia barely moves 540->560 and then sweeps 60 degrees by 600, so pinning the ends of the handoff window left the interpolation 23 degrees ahead of it in the middle -- more than the craton's own radius. Pinning the ends of a window says nothing about its middle. And a verification that RE-DERIVES geometry can repeat the very error it is checking for: the first "on land at every age" result was produced by a broadcasting bug and was wrong. Sample the shipped texture instead.

### 7.16 The harness on software GL

Every render in WP-10 rounds 1–3 was taken headless on SwiftShader, which is pixel-faithful
and slow in ways that look like hangs. The rules that came out of it, each after it cost time:

- **A page load is seven minutes of compile and a framing two to three** — and *anything else
  running on the machine doubles both*. A numpy bake beside Chrome took a framing from three
  minutes to eight (2026-09-03). Serialise: bake, then render, then measure.
- **Wait on a PID or a marker file, never on a process pattern.** `pgrep -f "node shoot.js"`
  and `pkill -f` both match the shell that runs them when the pattern is in their own command
  line, so the wait never ends (§7.11). The round-3 runner waits on the expected PNGs by name and
  kills Chrome by the PID it launched.
- **Freeze the page for an A/B.** A knob sweep is several page loads, and any shader edit
  between them changes what "baseline" means. Copy `index.html`, `app.js` and `shaders.js` to
  `_old.html` / `_app_old.js` / `_shaders_old.js` (gitignored) and point the driver at it with
  `?app=_old.html`; the new page and the frozen one then render the same fields through their
  own shaders, in any order.
- **The driver forwards every query key it does not consume**, so `?erg=0`, `?plat=0`, `?arc=0`,
  `?basin=0`, `?atlasN=` and the rest run through `_verify.html?shots=` unchanged; and
  `?quick=1` skips the camera-still loop (the camera is derived from the state, there is no tween
  to wait for) and waits on field residency instead — two renders a framing instead of six.
- **Two renders of the same page differ** by up to 0.85/255 mean under contention (round 2), so
  an A/B number under about 1/255 is inside the harness unless the pair was taken back to back.
- **An empty framebuffer from `APP.snap` can be a one-off** under contention; re-run before
  reading anything into it.
- **At an exact keyframe age the bound pair WAS (the next younger keyframe, this one).** Age 0
  interpolated frames 49 and 50 at t = 1, and the interval kinds (`_t`, `_f`, `_v`, `_p`) bound
  from frame 49 — `fut_0005`. A field baked for "age 0" alone was therefore not the one the
  shader read at age 0: the first belt-type A/B (round 3) came back null for exactly this
  reason. Since the Atlas port (September 2026) `frameAt` is a binary search and an exact
  keyframe is itself alone ({i, j: i, t: 0}), so age 0 binds frame 50 (`phan_0000`) with no
  warp and no interval. An age strictly inside an interval still binds the interval kinds from
  its younger keyframe.

### 7.17 Sixteen texture units

A fragment shader gets `MAX_TEXTURE_IMAGE_UNITS` samplers: 16 on Apple silicon (ANGLE over
Metal), on most desktop GL, and as the WebGL2 minimum. The SwiftShader the WP-10 rounds were
reviewed on (§7.16) reports 32, so the five samplers rounds 2 and 3 added — the fold and
drainage coordinate pairs and the atlas — took the terrain shader from 15 units to 20, linked
there, and failed on the M1 at the first framing of the deploy review: one console line,
`FRAGMENT shader texture image units count exceeds MAX_TEXTURE_IMAGE_UNITS(16)`, and a black
globe under a page that otherwise worked (2026-09-03).

The fix is structural (§5.8): the four small per-keyframe fields — `_t`, `_f`, `_q`, `_x` —
share one 1024×1024 texture per keyframe, packed on the GPU from the decoded bitmaps
(`stackFill()` in app.js; `stkTect()`, `stkFore()` and `foldTaps()` in the shader), which
returned the shader to 16 units with the atlas and the noise lattice kept. `check_shader.py`
now counts the samplers each shader reads and refuses above 16, so a shader that would fail on
real hardware cannot pass the build again; `?show=8` and `?show=9` draw the packed fold and
drainage coordinates as sawtooth ramps, which read as clean bands when the 16-bit decode is
exact and as speckle when a tap has blended bytes.

The lesson is the one §7.12 and §7.16 already carry: a review environment is a proxy, and every
limit it does not share with the hardware is a blind spot. Units, precision, extensions,
maximum texture size — the list of what the harness differs in wants writing down and checking
in the build, not discovering per deploy.

### 7.18 A fallback that always succeeds hides every omission

The old icon binder matched name substrings and, failing that, drew any land organism as a small
reptile and any sea organism as a fish. It never failed, so nothing ever reported that *Ursus*
had matched a coyote, that *Megatherium* and the South American hoofed mammals had matched
nothing and fallen through to a rodent-like default, or that kelp was a fish. The same shape
produced the misplacements: a province's marker list had no time and no place on it, so there
was nothing to check Bison-at-60-Ma against. **A value with no declared lifetime, place or form
cannot be wrong in any way a script can see.** The registry makes each of those a field, the
binder has no fallback (an undrawable taxon fails the build), and the approximations that remain
are declared and counted. When adding a default, make it loud and make it countable.

### 7.19 "Everywhere" is three different claims

`cosmo` on a land taxon was read literally and put ants, termites and dragonflies on Kerguelen,
frogs and water lilies on the Antarctic ice sheet, and bony fishes on the Seychelles. A
world-wide range means the inhabited continents; it does not mean mid-ocean crust, ice sheets or
polar desert, and a generous wildcard is exactly where a generous default does its damage
(§7.18). The three rules in `biota.at_home` and `is_polar` each have a date on them, because
each was false before it was true: Antarctica was forest, the High Arctic was forest, and
Mauritia was part of Madagascar.

### 7.20 A point is not a footprint, and a box has corners

Region codes turned out continent-sized, so endemics leaked across them; the first fix — a
lon/lat `box` per taxon against the label's point — leaked at the corners: a rectangle round
Amazonia contains Lake Titicaca. What worked was three things together: an anisotropic reach per
label (the Himalaya is 2,400 km by 200), habitat that knows altitude (a lake at 3,800 m is
`alpine`, not a lowland wetland), and an explicit `avoid` for neighbours two degrees apart.
**Review the output listing, not the rule**: every round of this was found by printing
"taxon → labels it lands on" for the present day and reading it, never by reasoning about the
filter.

### 7.21 Evidence databases have homonyms and coarse bins

The PBDB resolved *Acanthostega* to a bryozoan, *Knightia* to a gastropod, *Mauritia* to a
cowrie and *Archaea* to a spider; PhyloPic does the same for silhouettes. Raw first/last
appearances are set by single outliers and by occurrences binned to a whole period, so robust
dates are the 4th–96th percentile of occurrence midpoints. It files most non-mammalian synapsids
under class "Osteichthyes". Treat a database as a witness to cross-examine: match on
classification as well as name, and let an authored `cls` replace the record outright.

### 7.22 A note written for one card is shown on every card

A registry note is displayed wherever the composer places the taxon, so "a fanged fish of the
interior sea", "the likely source of the Red Sea's name" and "primate hands begin here" each
turned up on the wrong ocean or continent. Registry notes are place-neutral by contract; the
sentence about a taxon at a place lives in that label's curated list, and the app applies it
only in the runs where the taxon is curated there (`run[6]`).

### 7.23 Headless Chrome for DOM proof

`file://` URLs containing a space are mangled (this project's path has three): render from a
space-free temp dir. `--headless=new --screenshot` does not exit on this machine: wait for the
file, then kill the PID you launched, never a pattern. Booting the whole WebGL app to reach a
DOM panel costs ten minutes of software GL; lifting the app's own functions out of `app.js`
by name and running them against the real JSON and CSS proves the same source text in seconds
(`verify_cards.py`).

### 7.24 A palaeo coordinate on modern land is tracked on the wrong continent

`build_labels` plate-tracks any coordinate that is land today. A label authored where its
feature sat in its own era — the Gilboa Forest at its Devonian position, which is Brazil now —
passes that test and rides South America to 85°S. Nothing complains: the label draws, moves,
and looks plausible. `audit_label_plate.py` caught eleven by reading continent names out of the
descriptions; eight more had descriptions that named no continent. The second detector needs no
text: the biota registry already records each palaeo-frame label's present-day home crust
(`biota.LABEL_HOME`), and a tracked coordinate outside its own home is the defect. **Two
independent statements of the same fact, kept for different reasons, are a check on each other.**

### 7.25 Two provinces with one name are one province

`provinces.py` keys provinces by name. The Late Palaeozoic and Mesozoic marine schemes both
produced a "Tethyan Realm", and whichever was registered first supplied the paragraph for both:
the Pennsylvanian Absaroka Sea was headed with Cretaceous rudist reefs. A name that is a key must
be unique across every scheme that can emit it.

### 7.26 A batch writer that regenerates its file throws away what tools attached

`taxa_src/*.py` write their registry file from scratch, which is what makes them the source of
truth — and what silently discarded the PBDB evidence, the reviewer's `pbdb_ok`/`place_ok`
verdicts and every hand edit on the next run. The writer now carries a whitelist of
tool-attached keys forward from the previous file, and every authored change goes back into the
batch source, never into the JSON alone.

### 7.27 A coordinate on the right crust can still ride the wrong plate

The Tethyan Himalaya label sat at (88, 29): Indian rock by every description, and `pbdb.region_of`
agreed, so §7.24's detector passed it. But plate polygons have edges, and that point is 30 km
north of the Yarlung suture in the rotation model's static polygons — on the Lhasa terrane. At
110 Ma the card stood at 12°N showing India's fauna while India was at 43°S. The present-day
check cannot see it; the plate id can. The third detector in `audit_label_plate.py` maps each
label's home codes to a continent and holds the tracked point's plate block against it. **A
present-day test of a present-day fact says nothing about the track; test the thing that moves.**

### 7.28 A name resolved by nearest neighbour drifts with the neighbour

The province model keys its best provinces on the BLOCK a label stands on, matched by exact name
first and nearest reconstructed anchor second. "Amuria" is not the model's "Amuria / Mongolia",
so it fell to nearest-anchor; the label at 122°E tracks with North China in the rotation model,
and North China's anchor was nearer at 265 Ma than Mongolia's. The card's banner read *Cathaysian
Province* over an Angaran list. `provinces.LABEL_BLOCK` names the block for the fifteen labels
whose names differ from the model's. **When two systems name the same thing differently, write
the alias table; a fallback to "nearest" is a guess that changes with the age.**

### 7.29 A repeated key in a dict literal keeps only the last entry

`taxa_src/ranges_within_regions.py` grew round by round as one `PATCH = {...}` literal, and a
name refined in two rounds was written twice. Python keeps the last: Quercus lost its
present-day box the round it was given a time-sliced range, Streptelasma its latitude band when
it got a range. Nothing warned; the earlier field was simply gone from the next regenerated
file. Fifty-one names were affected. The table is now read from its own source with `ast` and
duplicates are merged field by field, later over earlier. **A literal that is appended to is a
log, and a log needs a merge rule; a language that silently discards the earlier entry will not
supply one.**

### 7.30 A dark face can be clamped shade, not colour

The Palaeozoic "prisms" looked like a two-tone albedo -- one flank dark brown, one tan -- and
the first erosion relief changed the dark face by nothing. `?show=14` (the albedo alone) and
`?show=15` (the lighting alone) split it in one render: the belt's colour was one uniform
grey-brown, and the dark face was the hillshade CLAMPED AT ZERO. The base lights its 47 km
stencil at ~156x, so any smooth flank steeper than about half a per cent that faces away from the
sun is tilted past the sun's 39 degrees and is uniformly black, and nothing added on top can turn
a facet back into the light. **When a surface does not respond to a change in its normal, look at
the lighting alone before the colour: a saturated multiplier hides everything under it.**

### 7.31 Rescaling an absolute coordinate by a varying direction makes whorls

The fold-fabric compression in `elevDetail` stretched the noise along strike by rewriting the
ABSOLUTE material position, `d - gFold*(dot(d,gFold)*k)`. Where the strike field curves -- the
contours round a dome, a crest's end -- a rotation of a hundredth of a radian moves that point by
nearly a noise cell, and the noise wrapped into concentric fingerprint whorls round the high
ground. They survived every knob anyone thought to try (`?plainsK=0`, `?nodrain=1`, `?erg=0`)
because none of them owned the term. A domain transform must be applied to the LOCAL offset about
a point that does not move, or be keyed to a field whose value varies smoothly (a potential, the
way `_q` is), never to the global position under a rotating frame.

### 7.32 A medial axis grows an arm to every bump of its outline

The future's collision ranges are built along the medial axis of each overlap zone, and the
first cut drew starfish over North Africa and Siberia at +150 Myr: a crenellated, roundish zone's
skeleton sends an arm into every lobe of its edge. Two fixes, both needed: smooth the outline
first (1.3 degrees), and keep only the SPINE -- axis points where the zone is at least 0.75 as
thick as its thickest part within 3.5 degrees, since an arm into a lobe thins as it goes.

### 7.33 A rotation axis written in one frame and applied in another

The pop-in. `platerot.json` stores each plate's rotation to 0 Ma as an axis and angle in z-up
geography, (cos lat cos lon, cos lat sin lon, sin lat), and `build_platefield.py` computes it that
way; the shader's `dirFromUv` is y-up with latitude mirrored, (cos lat cos lon, −sin lat, cos lat sin
lon). The axis went to the GPU unmapped, so every keyframe's "material coordinate" was a rotation
about the wrong axis and no two keyframes agreed on where a piece of crust was. Every crust-keyed
texture -- the erosion relief, the lithology tint, the detail noise -- jumped at every keyframe,
by hundreds of kilometres in deep time, for as long as the feature (H2) had existed. Measured with
`?show=16`, which draws the material coordinate itself: 25 levels of change across the 405 Ma
crossing against 2.6 for an ordinary step; with the axis mapped (x, y, z) → (x, −z, y), 1.9 against
2.8. A second, smaller part: mid-interval the rotation was applied to the pixel's own direction
rather than to where its crust sat at keyframe A (`gMatOff`, `?matoff=0` for the old behaviour).
**Any vector that crosses from Python to GLSL crosses a frame: write the mapping down where the
data is loaded, and test continuity on the quantity itself, not on a render built from it.**

### 7.34 A roughness test is fooled by one sharp line

Scotese ran a narrow band of ±100 m noise along each schematic crest. An RMS over a ~120 km window
read that single line as a rough belt, so the relief deficit said nothing was missing exactly on
the crests -- the one part of a prism that most needed relief -- and the first bake left every
crest a prism (the weight map showed holes along each one). The mean absolute value discounts a
sparse line (real terrain's is a steady 0.68 of its RMS at every height), and the past is now
decided by age rather than by any local test. **A statistic that squares its input is ruled by its
rarest values; when the thing to detect is "a smooth surface with one sharp feature", square
nothing.**

### 7.35 The control for synthetic terrain is the real terrain, degraded and regrown

Every synthesis this project has drawn was judged against what it replaced, and each looked like
an improvement. The control that finally calibrated the baked relief was to blur today's belts to
an envelope (a 60 km gaussian, the scale of Scotese's), run the whole bake on them, and put the
result beside the real Himalaya, Alps and Andes in the app. It exposed four defects no before/after
could: the amplitude normalised over too small a window (real relief is patchy), tables that ignored
regional slope (plateaus came out as rugged as flanks), a distribution that was Gaussian where the
real one is heavy-tailed, and "strike stripes" that drew worms. **When the question is "does it look
real", the reference must be the real thing put through the same pipeline.**

### 7.36 A quantile table must carry the tails that make the character

The first distribution map stopped at the 0.5th and 99.5th percentiles and clipped beyond them. On
real relief those tails are where the character is -- the finest band's 99.99th percentile is +11
standard deviations, its kurtosis 18 -- so the synthesis was capped at kurtosis 4 whatever else was
done. The table now runs from the 0.01st to the 99.99th percentile, and the map is fitted where the
table was measured (belts over 900 m), not over every upland, which had put the extremes in the
foothills.

### 7.37 Averaging a drained surface dams it

The baked relief drains everywhere by construction, and the lake bake still filled its valleys with
lakes -- 1% of the 400 Ma belts, against 0.19% before, and different lakes at each keyframe. The
lake bake reads the elevation at half resolution through PIL's bilinear filter on the 8-bit
encoding, and averaging a narrow gorge's walls into its floor raises the outlet above the valley
behind it: every narrow outlet becomes a dam at the coarse scale. Checked where the consumer reads
(`relief._lake_view` reproduces the resize and the encoding) and filled there; the source's own
basins are kept. **A property guaranteed at one resolution is not guaranteed after resampling;
check it where the consumer reads, through the consumer's own path.**

### 7.38 Python's `hash()` of a string is salted per process

The sea floor was not reproducible: two bakes of 400 Ma with identical code and inputs differed in
69,466 ocean cells by up to 1.8 km, and an A/B of the lake fix would not repeat. `PYTHONHASHSEED=0`
made it deterministic, which named the cause: `seamounts.py` seeded each hotspot chain with
`abs(hash(name))`, and CPython salts `str` hashes per process. The bakes run in a worker pool, so
every worker drew a different chain for the same named plume -- the seamounts along a hotspot track
re-rolled between neighbouring keyframes baked by different workers, and no two builds agreed.
Fixed with `zlib.crc32` (`seamounts._name_seed`). **Any seed derived from `hash()` of a string, or
from iterating a `set` of strings, is a per-process random number; test determinism with two
different `PYTHONHASHSEED` values, not with a repeat inside one process.**

### 7.39 A quantity smaller than the encoding's step is not in the data

The shipped elevation is 8-bit and sqrt-encoded: one code is `(4/255)·sqrt(8000·z)`, 20 m at 200 m,
63 m at 2 km, 89 m at 4 km, and the AVIF codec adds its own error (33 m rms, up to 150 m, over the
400 Ma belts, where rugged relief costs the encoder most). Three consumers read differences smaller
than that as data. The lake bake filled codec pits as lakes -- on one keyframe the codec alone
doubled the belt lake cover -- and now keeps a closed basin only if it is at least one code deep at
its spill level (`bake_lakes.drop_unresolved`). The shader's local relief `rug` read a code step on
a plain as relief along every code contour (the prairie squiggles), and now subtracts half a code
from each difference. **Before a threshold reads a small difference, ask what one step of the
field's own encoding is there.**

### 7.40 Blend the values across a boundary, not the coordinates

`relief.material` smoothed each pixel's 0 Ma position over ~1° so two plates' frames would blend
instead of stepping. Two plates' 0 Ma positions can be thousands of km apart, so inside a ~300 km
strip the coordinate SWEPT from one frame to the other: the crust stretched 6–46× along every
boundary, and every noise evaluated on it -- the seed, the massifs, the lithology, the sheets --
turned to sub-pixel stripes running down the belts' axes, which are sutures. `relief.Material` now
keeps each plate's own frame, evaluates the noise in each, and blends the values
(`sum w n / sqrt(sum w^2)`, which keeps the variance). The same holds for a phase: the sheets'
phase drifts are a fraction of a cycle, or the blend ramps through several cycles and draws
stripes again. **A coordinate interpolated between two frames is a position in neither.**

### 7.41 A first difference is zero on every crest

`rug`, the shader's local relief, was the gradient over ±31 km. A gradient vanishes at every
extremum, so through a rugged range it read saturated on the flanks and fell to nothing along each
ridge and valley axis (`?show=6`: white with black squiggles), and everything keyed to it followed:
the bare-rock gate put the lowland colour -- laterite orange, dune fields -- back along the lines,
and the detail amplitude pulsed with the phase of the ranges. The second difference over the same
taps is largest exactly where the first vanishes; for a ridge spacing of four baselines the sum of
their squares is the same at crest, flank and floor. **A measure of "how much relief" must not
depend on where in the waveform the pixel sits.**

### 7.42 A stream-power landscape drains across strike

Thrust sheets forced into the landscape model's uplift and erodibility at a 16:1 contrast did not
make the belts linear: its own bands measured an orientation coherence of 0.31–0.35 against real
belts' 0.38–0.53. At steady state the drainage runs down the regional slope, across strike, and
the sheets only put steps in its transverse profiles. Real belts are linear at the RANGE scale
(~100–500 km: the Rockies and the Rocky Mountain Trench, the Subandes and the Altiplano) because
there topography is structure -- uplifted sheets and basement blocks, synclinal and fault-bounded
valleys -- not dissection. So the 2–4 px band mixes the major ranges into the model's own, and a
fourth band (σ 4–8 px) is laid from sub-belts and calibrated to real belts; the control's
coherence in the 1–2, 2–4 and 4–8 px bands came to 0.43/0.44/0.51 against the real 0.38/0.44/0.53. **Ask which process
sets a scale before asking a model of another process to produce it.**

### 7.43 A difference of noise across a wide baseline is not a slope

The land hillshade differenced base plus procedural detail over ±23.5 km. For the base that is a
smoothed gradient; for every detail octave finer than the baseline it is two unrelated samples of
noise, which varies across the screen at the noise's own scale and belongs to no hill -- no lit side,
no shadowed one. At globe zoom that reads as grain a pixel wide; at close zoom it was 5–20 km clouds
over the Po plain as thickly as over the Alps, and so were the grain's random normal tilts (§5.12).
**Take each band's slope over a baseline matched to the band, or let it stand down when it is no
longer finer than a pixel.** `?show=15` (lighting only) is the view that shows it.

### 7.44 A threshold on a lossy field's derivative must clear the codec's error

`rug` allowed half a code for the 8-bit quantisation. The elevation is AVIF, and its transform
blocks add about a code at their edges (0.96 against 0.31 inside a block on the Alberta prairie,
3.1× at 16 texels, 2.0× at 8). Where real relief is a code or two, the block edges were `rug`, and
every threshold on it -- bare rock, alluvium, erg and hamada, the dissection gate -- drew
rectangles. Lossless would remove the cause at 5.2× the bytes (about +200 MB); a threshold turns a
one-code step into a hard edge, so decisions read `rugC` with the whole error allowed while
quantities that merely scale keep `rug`. **Measure the step energy on block boundaries against
off-boundary before blaming the model (§7.13).**

### 7.45 A track's first entry is not the present

`biota.label_point` took a label's present-day point as `tr[0]`, which held while every track
started at 0 Ma. A name that continues into the future carries its future points ahead of it
(−95 … 0 … 55), so the Himalaya's "present" became its +95 Myr position at 12° N and six Tibetan
taxa fell outside their ranges (`audit_biota`, 0 → 6). The interpolators that clamp at the
youngest end were right by construction; the one that meant "today" was not. **Look up the entry
for the age you mean.**

### 7.46 A weight set inside one branch is zero in the other

The close-zoom weight was first computed inside the sub-63° branch of the land gradient, and the
grain that reads it lives in the colour block, which both branches reach -- so above 63° it stayed
zero, and the Arctic kept every cloud the fix removed elsewhere, with no error and no warning. A
per-pixel quantity that describes the camera, not the branch, is set before the branch.

### 7.47 A validator that reads a file tests the file

`audit_deeptime`, `audit_island_biomes` and `audit_land_grain` measure screenshots on disk. From
9 August to 26 September they read the same August files while the shader changed under them, and
every build printed their passes. Re-shot, the Permian check failed (0.43 green against a 0.32 cap)
-- and the failure was the framing's, not the map's: 2E 45S at 280 Ma is southern Gondwana's
temperate belt (median rain 0.092), where the Early Permian had coal swamps, and it had passed in
August only because an older palette drew that belt drier; the model's own desert heart, 7.6E 23.4S,
reads 0.01. Both halves were invisible while the file was stale. `build_site_shots.refresh()` now
re-takes every shot older than the shader, the app, the fields, the labels or the audit that frames
it, before those audits run, and stops the build if one does not land. **A test's input has a date;
check it before reading its verdict.**

### 7.48 Push colliding plates apart along the contact, by no more than they converged

The first collision rule pushed each plate back along the relative velocity and resolved the whole
standing overlap every Myr. An oblique or sliding contact is never separated by a push along the
motion -- the push runs along the boundary -- and an overlap that cannot be undone (an island
engulfed, two plates welded after they met) was re-pushed a little further every step, for a hundred
steps: North America's Chukotka ended 3,800 km inside Siberia, in smears thousands of km long.
Each plate is now pushed down the gradient of its depth inside the other, which always separates
them, and by no more than the step's own convergence. **A correction applied every step must be
bounded by what that step did, or it integrates its own residue.**

### 7.49 Push the plate, not only its continents

The overlap is between continents, and the push was applied to continental cells only. Across
Indonesia -- a hundred small blocks between marginal seas -- every block was shoved back while the
sea floor of the same plate round it stayed, which sheared every block's edge; over 150 Myr that
combed Asia and Australia into each other in long feathers of land and sea, with the new ocean
backdrop in the cracks. The push now moves the plate's whole leading edge within `W_DEF`. **What
decides WHERE a force acts and what it moves are different masks.**

### 7.50 A hole in the claims is filled by whoever lies beneath

After the push, some cells in a collision zone are claimed by no plate at all (the frames were
pushed over another plate's material), and the renderer gave them the new-ocean backdrop -- or, worse,
the Pacific's floor, which is carried rigidly north-west for 150 Myr and so lies under all of East
Asia, claiming every gap the continents leave. Neither was visible to any rule downstream: an
unclaimed or Pacific cell has no strain of the plates round it. The Pacific now ranks below every
other plate's ocean (it goes down at every trench round it), and a weak cell enclosed by strong
crust is a tear, mended from its surroundings. **A fallback claimant must be the one physics puts
underneath, and a gap inside a plate is not an ocean.**

### 7.51 The box chooses the stretch of coast; the facing chooses the coast

The Andean arcs rose by distance from ANY coast inside a lon/lat box. The New England arc's box
runs to 83 W, where the Gulf of Mexico is ~250 km away, so the arc stood up across Georgia and the
box's own edge became a 1,000 km ruler-straight scarp, carried with North America all the way to
Pangaea Proxima. Each margin now has a facing azimuth and half-angle, the arc is measured from the
box's coast whose outward normal faces the ocean going down beneath it, and the box fades over its
outer 3°. **Anything rectangular in the input comes out rectangular after any amount of rotation.**

### 7.52 Store the rotation the consumer applies

The shader's material coordinate applies the stored rotation to a pixel's current position to find
where that crust is today, so the past stores age -> present. The future bake stored present ->
future, the forward rotation: every crust-bound texture in the future slid the wrong way, twice as
far each keyframe, and looked plausible doing it -- both directions give a smooth track. The
future's quaternions are now `logm(R(t).T)`. **Read the rotation's direction off the code that
applies it, not the code that makes it, and test it against something that moves (§7.33).**

### 7.53 A validator's replica of the shader drifts from the shader

`ice_audit` reimplements the shader's snow and glacier terms in numpy to measure drawn ice. Several
rounds of shader changes (the mass-elevation effect, sub-grid peaks, the snowfall ramp) went in
without it, and the audit measured an ice the app no longer drew. Rebuilt term by term. **A
replica is a second statement of the same fact (see the memory "two statements check each
other"): change both in the same commit, and diff them when either moves.**

### 7.54 What is under the ice paints through it

Bare-rock tone, the erosion tone, the atlas and dissection tones and the grain normal were computed
for the ground and composited under an ice fraction that was not everywhere 1 -- so Antarctica
showed grey bedrock patches and half of Greenland drew black where the relief's tone reached through
thin ice. `thruIce` now gates every ground term by how much ice is on top. **A layer above is a
gate on every layer below, not one blend at the end.**

### 7.55 One cycle per pivot cell breaks every gully once a wavelength

The erosion relief's stripes are a phase-vector sum of pivots, each drawing a stripe through
itself; the strongest pivot changes every cell, and at one cycle per cell the phase jumps once a
wavelength along any gully. At close zoom that was the herringbone: dashes a wavelength long.
Reducing the pivots' jitter changed nothing measurable; cells two wavelengths across at two cycles
each made the gullies continuous at the same nine pivots a pixel. **Find which scale a pattern's
length is tied to before tuning the parameters that only look like its cause.**

### 7.56 A stale integrated state loads fine

The future engine's deformation is integrated once (`--integrate`, ~6 min) and read by every later
step. Edit the storyline or the collision code and forget to re-integrate, and every keyframe still
renders: the plates simply carry the old collisions under the new motions. The saved states now
carry a fingerprint of the rotations, the constants and the integrator's own source, and
`load_state` refuses a mismatch. **A cache must be keyed on everything that made it, including
code.**

### 7.57 Two models agree at the present and nowhere else

`plates_time.json` is Merdith et al. (2021) in Merdith's reference frame; the terrain is PALEOMAP's. At 0 Ma they coincide, so every check made at the present passes -- and the arc channel (`build_arc.py`), the boundary overlay and the first trench attempt were all in the wrong frame for every past age. Measure alignment at several ages, never only at 0: the share of trench vertices on dry land went 19% at 0 Ma, 26% at 5, 33% at 20, 41% at 150; the old arc band and the corrected one overlapped at IoU 0.01 at 100 Ma. Carry lines between models through the present on the plate they belong to (`trench_field.terrain_lines`), or rubber-sheet them (`reframe_plates.py`).

### 7.58 A slot index is not a plate id

The `_p` slots are ranked by area in EVERY keyframe (`build_platefield.bake`), so slot 3 at 0 Ma is not slot 3 at 30 Ma. Rotating a present-day point by `platerot["rot"]["30"][slot_at_0]` threw the Andean trench 1,100 km out into the Pacific. For a present-day point use PALEOMAP's own plate id (`plate_field.plate_raster(0)`) and its rotation model; the slot table is only for the shader's own per-keyframe lookup. (Probe well inside the plate as well: 80 km from the Andean trench is still offshore, in the Nazca polygon.)

### 7.59 A feature of the boundary cannot ride either plate

Every crust-bound field is carried between keyframes by the displacement warp, and on the ocean side of a trench that is the subducting plate, moving 250-500 km a keyframe. A trench carved into `_e` would slide under the margin at the start of each interval while the next keyframe's copy swept in from far out: two half-depth trenches and a jump at every crossing. Ship a boundary feature as a DISTANCE, read it unwarped, and blend the two keyframes' distances rather than their rendered profiles -- the mix of two distance fields of a line is the distance field of the line in between.

### 7.60 The texture filter blends "no data" with data

A signed-distance band that ends against a "no field" value is poisoned at its edge by bilinear filtering: the filtered value passes through every distance on the way to the sentinel, and draws a trench (or a shelf break) along the band's edge. Read the four texels by hand and drop invalid ones from the weights (`trTap`). And never let the sentinel be alpha 0: a lossless WebP encoder may zero the RGB under a transparent texel -- "none" is 1, and the writer passes `exact=True` and re-reads the RGB to prove it.

### 7.61 A one-shot balance swaps which taxon is everywhere

Every card scores its candidates alike, so charging the over-used taxon moves every card to the same runner-up: Girvanella on all 40 cards at 400 Ma in the first pass, Leiosphaeridia on all 40 in the second. Iterating the charge (dual ascent) pushed cards toward phylum-level names wherever the pool was thin. What varies across cards is the place: among candidates within `PICK_TIE` points of the best, a card takes the one its stable hash names.

### 7.62 A province's markers, all leading, make every card the same

Each eligible province marker entered at 500 + score, ahead of any fill, so a province with eight markers filled the whole flora section of every card in it (Ginkgo and Araucaria on 75% of cards at 150 Ma, one plankter on every Devonian sea card). One marker per fauna/flora section leads, rotated by the label's hash; microbes and plankton lead nothing -- no one knows a province by its acritarch.

### 7.63 The regional slope overstates the shore

The waterline warp scales a lateral shift by the regional slope, and a 62 km stencil that reaches a mountain range reports a steep slope where the coast itself is flat: the first version flooded pools on the plain at the foot of a range. Gate by the coastal zone (the four 31 km taps must see both land and sea), cap the slope, and bound the shift by the band it may act in.

### 7.64 One timing run is noise

Identical timing runs gave frame p50s of 11.5, 11.9 and 14.2 ms, and a single on/off pair put the trench's cost anywhere from +1 to +5.5 ms. Interleave on/off repeats and compare medians and minima; then split the cause -- a strength of 0.001 ran every tap and changed no elevation, which showed the taps were free and the cost (~2 ms on a coastal close-up) was the effect: the trench is real deep floor and gets the abyssal fabric.

### 7.65 A cloud drawn as its own system reads as ground

3.17's stratocumulus decks asked only for land to the east, so every gulf, bay, seaway and shelf sea of every age grew one; and they were drawn with their own texture (a mesh of Worley cells) out to an edge set by the coast. From the user's first look after release: "a white shade or pattern that appears and moves with our continents -- it is unclear if these are supposed to be clouds or parts of the land". A feature keyed to the coastline moves with the continents by construction, and a texture no other cloud has reads as a surface. The deck now needs the physics that makes one (deep water, open ocean to the west) and thickens the weather field already there with a sheet from the same noise family. The same rule as §5.12's clouds: one system owns a scale band (the memory note on two systems texturing one surface), and a feature tuned in close-ups must be looked at from a hemisphere away and in the time lapse before it ships.

### 7.66 A zero is data to every reader that averages

"Unmasked averages eat small land" -- the Kauai finding that the climate solve's smoothing and the shader's `rainTap` were both fixed for -- is the same fault at every coastline. A field defined on land and stored as zero on the sea is read by bilinear filtering, blurs and warps that know nothing of the mask; each one reads the zero as "dry". Fixing readers one by one never ends -- the texture unit's own filter is a reader the shader cannot change. Fill the undefined region in the DATA with a value no reader can mistake (a smooth average of the defined neighbourhood), then find the readers that used the zero on purpose (the plumes' offshore fade) and give them their rule explicitly.

### 7.67 A finite difference of filtered noise is a spike train

The GPU interpolates texture samples with a handful of bits of sub-texel position, so any texture-backed noise is a fine staircase. Its value is fine; its derivative over a short baseline is spikes. The cloud wind was exactly that, and the spikes -- amplified by a whole cycle of travel -- scattered neighbouring pixels' clouds tens of km apart. Take gradients analytically (value noise has an exact one) or over baselines many sub-texel steps wide.

### 7.68 A cross-fade of two unrelated fields is a haze

Blending two independent textures at 50/50 halves the contrast of both; for cloud that is a grey veil over the whole sky, half the time. Where two states of an evolving field must hand over, hand over through a threshold: the outgoing one erodes from its thin edges, the incoming one grows from its cores, and the union of the two is always made of full-contrast pieces. Calibrate the thresholds on the real input so the mean does not drift.

### 7.69 Advection by the whole clock shears

Displacing a texture by wind x time, with the wind varying from place to place and time unbounded, stretches the texture by time x the wind's gradient -- minutes of it turn any cloud into parallel threads. Advect only within a bounded renewal cycle, or anchor features that belong to the ground (orographic cloud) and let them evolve in place.

### 7.70 Two line fields cannot be blended

An orientation is a line, not an arrow; mixing two directions 90 degrees apart flips abruptly along the contour where the weights cross, and draws a ruled seam. When one fabric overprints another (bending faults over abyssal hills), add them as separate terms and fade the old one; they cross, as they do in nature.

### 7.71 A band ends where it ends

A field shipped in a band (the trench distance: 70 km behind a margin, 240 behind an arc, 110 past a line's end) is only filled in at its edge, and every term still alive there is cut in a straight seam: the arc's flank where the band ended short of it (3.17 had this faintly), the fault set, a bowed wall. Make every term finish inside the narrowest band edge it can meet; probe the band where a term needs room (the arc, 215 km landward on the pixel's normal); and trust anything derived from the field's gradient only where that gradient is what a distance's must be (magnitude one).

### 7.72 A borrowed texture traced along a curving coast shears

The deck's first source band followed the Peruvian coast, which swings 7 degrees east between 11 and 18 S: a vertical line in the target became a diagonal in the source, and the borrowed stratocumulus came out as diagonal streaks. Borrow from a fixed window and let the target's own geometry say where the texture shows.

### 7.73 A terrace at the threshold pins the contour to the texel centres

A bilinear field crosses a threshold in proportion to the values either side. Where one side sits a hair past it (the source's coastal lowlands at 0 m: +0.12 m after encoding) and the other well beyond (−10 m), the crossing is at the near texel's centre, and the contour is a polyline through centres with the mask's own stairs -- at any magnification. Look at the histogram of the field round the threshold before trusting its contour: a spike at one code is a terrace, and the contour of a terrace is the mask.

### 7.74 Averaging across a lopsided edge is a minimum filter; blend sides, not metres

Smoothing heights across such a coast does not smooth the coast: +0.12 averaged with −10 is sea wherever any tap is sea, so the terrace is eroded by the tap pattern's own square and every one-texel island goes with it. What is symmetric across a coast is which side a point is on. The same holds when two decisions are blended: mixed as metres, a neighbour at −10 m outvotes a ±6 m indicator at any weight under 0.9 (two rounds of shots differed by 657 pixels); mixed as sides in −1..1, each gets its weight.

### 7.75 Three fixes that change nothing: draw the decision

Three in-shader waterlines (averaged heights, a B-spline of the land indicator, the two blended as sides) each rendered the same stairs. Drawn as colour (`?shdbg=1`) and compared with the rendered land mask in a character grid, the decision was shown to be doing exactly what it was asked: the stairs were two texels deep in the mask, and no kernel one texel wide rounds a two-texel stair. The cure was upstream (a baked distance with the width a smooth coast needs). When a fix leaves the picture unchanged, render the intermediate it changed before writing a third.

### 7.76 A height band is not a distance

"Ground within 3 m of the sea" is 300 m wide on a steep coast and 30 km on a flat one, and on the terrace it is also true 60 km inland, at its landward edge -- where the first strand and the first tidal fringe duly drew a second shoreline along the texel stairs. Anything that hugs the waterline (a beach, surf, a marsh's reach, antialiasing) needs the distance to it: the baked one where it is trusted, |z| over the screen-space gradient elsewhere, and a ring test that there is sea within reach at all.

### 7.77 A flag sharing a channel with a value moves its own edge

The dry-basin flag was 255 against 0 and the shader cut it at a half, so its bilinear edge fell half a texel outside the mask, over the shore. With the coast distance in the same channel the flag is the top code alone, reached only inside the mask: the basin's rim -- sea by the heights, not dry by the flag -- drew as a blue thread round the whole drained Mediterranean. The flag is written one texel wider, from the canonical mask every time (read back out of the channel, each re-run would have grown it).

### 7.78 A pale palette stop is as wide as the ground is flat

The innermost ocean band was a near-white reserved for "the last few metres" -- tens of km of every low coast, because that is how wide the last few metres are on a shelf that falls a metre a kilometre, and a pool the old warp opened in the terrace read as a snow patch. A colour meant for a narrow feature has to be gated by the feature's width (a distance), not by the quantity that happens to be small there.

### 7.79 One output folder, two sets

`bake_sheets.py` wrote every width to `web/sheets`, and the lean set lived in `web/sheets2048` only because someone had moved it there once. Chained as "4096, then `--width 2048`" (3.20), the second run replaced the first's output and `sheets2048` kept the previous release's sheets: both sets wrong, every log line green. Caught by reading the manifest's width before building the site, not by any check. The output folder now follows the width (`web/sheets` at 4096, `web/sheets<width>` otherwise, `--out` to override). A tool that produces two artefacts must name both destinations itself.

### 7.80 True colour for one element of a stylised picture is a mismatch

Deep clear lakes really are near black from orbit, and 3.20 drew them so. But the sea beside them is not drawn in true colour: its level was raised twice on the user's call to a legible bathymetric blue (§5.3), and its hue follows the era. One element at photographic values inside a picture pitched brighter reads as a hole, not as realism -- worst in the Precambrian, where the reference it sits beside is teal. When adding a new kind of something the app already draws, derive its colour from the existing one's (here the sea's hue and shallow tone for the age) and depart from it only by the differences that are real (fresh water, size).

### 7.81 A guide that rises inland strands what follows it

The drowned valleys' guide first took each land point's own relief. Behind a low headland the relief rises inland faster than the distance term falls, so the guide peaked 50 km from the sea and the valleys were flooded in the middle and dry at the mouth: pools of fjord on Gondwana's cape at 440 Ma. Taking the relief from the nearest shore point makes the guide fall all the way inland. If the drawing assumes a field is monotone, build it monotone.

### 7.82 One pixel's slope does not know what coast it is on

The first drowned valleys asked the local slope whether the coast was rugged and which way was up. Every valley has a side that faces inland, so inlets came out as disconnected patches. Character belongs to a stretch of coast; bake it at that scale and let the pixel read it.

### 7.83 A solver that marches along the grid leaves its shadows square

Rain carried cell by cell along rows and columns makes a dry shadow with straight sides and square corners, and nothing downstream knows it is an artefact: the forest edge, the lakes and the snowline all followed it. It looks like a seam in the drawing, and an hour went into the plate raster first. Draw each input field on its own, in the picture's projection, before suspecting the code that reads them.

### 7.84 A coordinate that is rigid per plate jumps at every plate boundary

Any tone keyed to it jumps too, along the raster's staircase. Fading the tone out at the seam trades a line for a dead band. Reading it in both plates' frames and mixing half and half on the seam costs one more noise there and shows nothing.

### 7.85 "Lower than its ring" is every valley

On a 10 km grid a low cell in a range is a valley floor, not a river, and painted as water it floods the belt. Rivers and lakes have their own fields.

### 7.86 A line integral at a fixed step beats against its own step

Drawn out far enough to read from orbit, the flow noise of the snowball's ice showed even ripples across the flow. Stretching the noise's own coordinate (longitude as a direction, latitude at a sixth of its rate) gives the same streaks with nothing to beat.

### 7.87 One channel or three

`_p` was written as grey, and one reader took it with `convert("L")`, which is a weighted mean: harmless until G and B meant something else. Read the channel you mean.

### 7.88 A repair at draw time hides the error it repairs

`snapLabel` was written so that a name would never stand on the wrong medium. It succeeded, so a wrong coordinate looked nearly right, moved from frame to frame, and passed every audit that read `labels.json`. Correct positions in the build, where they can be checked, and let the app draw what it is given.

### 7.89 On the right kind of ground is not on its own ground

A desert's name on some other desert passes a land-or-water test, and a name that never jumps passes a motion test. Ask what crust is under it. Tracks can be run backwards: from the drawn position to the present day.

### 7.90 The largest landmass is a different thing at every keyframe

Rodinia, Pannotia and Pangaea Proxima were named at the centroid of the largest landmass. When a continent splits or joins, that centroid leaps (132 degrees for Pannotia at 620 Ma). Name an assembly on the one block that belongs to it all its life.

### 7.91 Longitude is not a distance near a pole

`trackPos` interpolated longitude and latitude separately, so a name at 86 S swept through half the map between two keyframes. It now interpolates along the great circle; craters and lava provinces use the same function.

### 7.92 A blend toward a shallow floor cannot flood a plain

`z*(1-m) + (-depth)*m` is negative only where `m > z/(z+depth)`. A 100 m sea on ground 250 m up needs 0.71, so a soft footprint floods its middle and nothing else, and its outline is whatever the falloff was. Take the regional height out first, then put the floor in.

### 7.93 Re-encoding a field changes it everywhere

One edited corner of an `_e` means a new AVIF of the whole world, a code step here and there, and every field derived from it with thresholds (lakes, rivulets, coast distance) comes out different on the far side. Compare with the files from before and put back what is nowhere near the edit.

### 7.94 A smooth place may be a place the source did not draw

Two keyframes either side of a lens-shaped continent had highs, bays and islands. Before adding texture to something smooth, look at the same crust at every age in its own frame: the answer to what belongs there was three keyframes away, and texture alone would have decorated a placeholder.

### 7.95 Averaging two maps doubles whatever moved between them

The first borrowed 200 Ma had two Mongol-Okhotsk trenches: 210 and 195 Ma each have one, and the crust between had moved off the plate it is carried on. Borrow only where the keyframe itself is a placeholder, lean on one neighbour, and treat the two cells either side of a plate seam as unknown: they hold half of the next plate and carry it off as a thin line across the sea.

### 7.96 Relief that straddles a threshold draws the threshold

The shader and the derived fields cut the sea at fixed depths: -180 m is the shelf break, 0 the coast. Gentle relief on a floor that lies near one of them turns into a hard outline round every hollow, and it only shows close up, where the sheet hands over to the live globe. After changing any floor, look at one age at zoom 1.5 as well as at the sheets (3.27: 40 closed outlines at 340 Ma had become 268).

### 7.97 A sampler that looks free may only be unread

`check_shader.py` counts texture units a shader READS. `motA` was declared and bound but no longer read, so it did not count, and giving its unit a new field made 17. The terrain shader has none to spare: a small field goes into the packed stack (`_t _f _q _x _i`, now 1024x1536), and every read of the stack is in units of its height.

### 7.98 White in the shader is not white on screen

The daylight pass multiplies the terrain's colour by about 1.2 in linear light and then compresses it. Snow written at 0.93 clipped, and all the texture drawn into the ice was lost in it. Keep ice and snow at or below 0.84 and put the texture below that.

### 7.99 Two copies of a script that edits fields in place

`warm_rain.py`, `ground.py`, `old_floor.py` and `future_ground.py` read a shipped file, change it and write it back, and note its digest when they are done. Started twice, the second copy reads what the first has written and finds no note yet: the change is applied twice, and nothing looks broken. Restore from the previous release's fields and run one.

### 7.100 An alpha channel is not free in a 2D canvas

`_d` carries the rivers in its alpha since 3.29. WebGL reads the four channels as they are (`premultiplyAlpha:'none'`), but `drawImage` into a 2D canvas multiplies RGB by alpha and `getImageData` divides again: where alpha is 0, on the river itself, the drainage reads 0. Nothing in `app.js` reads `_d` through a canvas now. Do not add it back.

### 7.101 A sine hash of a large number is a different number on every machine
`fract(sin(n*12.9898)*43758.5)` with n in the hundreds loses its last bits to 32-bit rounding, and the 43758 multiplies them into a new value. Two graphics cards, or the shader and a script that copies it, then place a storm on different oceans. `shash` in `CFRAG` uses plain arithmetic on a small number; use it for anything that must agree outside one frame on one card.

### 7.102 A river that leaves a tile and comes back is two rivers

The carving works tile by tile, and a tile's rim lets water out. A river that wanders over the rim and back lost all its water there, and the Nile was drawn in two halves. Known rivers now carry a floor (`known` in `carve.js`) from the map or the parent tile. Any later change to the routing has to keep it.

### 7.103 `wl` jumps by 2,350 m at the edge of a dry basin

`wl` is the water level the shader draws against, and inside a basin below the sea (Qattara, the drained Mediterranean) it is -2350. Height over the water is therefore a cliff at the basin's outline. Anything that needs slopes has to use the map's own height there, as the carving's inputs do.

### 7.104 A cache key that knows the camera

`groundKey()` holds `uDisp`, the exaggeration of the heights, which follows the zoom. It is right for the ground cache, which is a picture from one camera. The carved tiles used the same key and were emptied at every step of the wheel; at rest everything looked fine, so no still picture could show it. Anything meant to outlive a view needs its own key (`pyrKey`), and a test that moves: ask `APP.pyramid()` for its coverage during a drag and a zoom.

### 7.105 A picture that reads itself is not drawn

The ground window's first layer (the world sheets) is drawn with the sheet shader, and that shader also *samples* the window. While the window was the target and still bound as a texture, the card refused the draw (a feedback loop) and said so only in the console: the old picture stayed, and the tiles were laid over it. Zoomed in, the window changes size with nearly every view and a new target hid it. Zoomed out the size is always the same, so a turning globe kept every earlier view's tiles, repeated in rows along the direction of the drag (August, 3.32). `_baseMat` has its own empty `tile`. A `uTileOn` of 0 does not help, since a bound sampler counts whether it is read or not. A coverage number (`APP.pyramid().fine`) cannot see this either: look at a picture taken in the middle of a fast drag, with the clouds off.

### 7.106 The moving globe is drawn from last bake's pictures

A change to `FRAG` shows at once on a still globe and not at all on a moving one, which reads the shipped sheets. 3.31 and 3.32 changed the look and shipped the sheets of 3.29, and every move of the slider flashed the old planet. A release that changes the look bakes the sheets, then `build_minis.py`, then `build_timeline_preview.py`, and bumps `SHEET_V` and `IMAGERY_V` (`app.js`, `ambient.html`).

### 7.107 A plate's slot changes at every keyframe

Slot 16 at 25 Ma is slot 17 at 20. Anything that follows crust from one keyframe to another has to go through `web/platetrack.json`; taking the same number at both puts Africa's ground on whatever plate stands there. Run `build_platetracks.py` and `build_slotpack.py` after any rebuild of the `_p` rasters.

### 7.108 A hard choice made from a coarse field shows its cells up close

`if(k<w)` per pixel, with `w` from a 10 km field, draws the field's stairs as soon as the camera is near enough. It looked like a fault in the carving, whose cells are the same shape; switching `uGround.x` off showed it was the real ground. Choose softly, and roughen the threshold at a scale finer than the field.

### 7.109 A texture coordinate that jumps becomes a cliff once water runs over it

A crust-bound noise jumps at every plate edge. As a tone it was hidden by the seam blend; as an input to the carving the jump was a step in the ground, and a stream follows a step for hundreds of kilometres. Anything handed to `carve.js` has to be continuous in every direction, and `gMatW` is not enough, since it marks only the seams where a broad tone would show.

### 7.110 East and north in the shader point west and south on the map

The step directions `Eax` and `Nax` in `FRAG` point west and south on the globe, whatever their names say, and the base light comes from the north-east. Slopes from outside (the carving's) need both signs turned, or ridges are lit from the wrong side and read as valleys.

### 7.111 A global that a later pass sets is only its default earlier

`gPxKm`, the size of a pixel, is set after the height is final. The coast line is drawn before that and read the default, 10 km, so its finest octave never ran at any zoom and nothing complained. The same goes for `gShoreSd`: `shoreZ()` runs only within 220 m of sea level, so on a steep coast it still holds 1000 and any rule built on it does nothing there. Before relying on such a value, draw it (`?shdbg=1`).

### 7.112 Noise octaves on one lattice line up

Value noise at 1, 2, 4 times one frequency on the same axes puts every octave's cell walls on the first one's, and dry ground came out corrugated. Turn each octave by a matrix (`TR`).

### 7.113 A look that fades with the pixel's size draws the tiles

The close ground is laid from tiles of several sizes at once. A tone, unlike a detail, that depends on `gPxKm` anywhere between 0.6 and 5 km differs from tile to tile, and the tiles' squares show wherever the surface is plain: it took an inland sea at 450 Ma to see it. Detail may fade in by pixel size if its mean is zero; colour may not.

### 7.114 A read from another target does not wait for the drawing

To time a pass on the card, read a pixel back from the target it drew into. A read from the canvas returned in 0.05 ms for passes that take 1 to 3 ms, on the Mac's tiled card, and made every pass look free. And a page that hands the card more than it can draw does not see it in its own timings: the wait turns up later, in whatever call comes next.

### 7.115 Small passes in a row are slow on a tiled card

Twelve pictures of 160x160 drawn in twelve passes took the Mac 11 ms, and the same twelve as cells of one picture in one pass 1.3 ms. Each pass that reads what the last one wrote waits for it to finish, so the time goes with the number of passes and hardly with their size. Gather first, then draw into one target with viewports.

### 7.116 A cache trimmed by age or level lets go of what is needed next

The parents' ground was trimmed finest level first, which is right for a still view and wrong as soon as a background job fills the coarse levels: the ground the view was waiting for went first, was cut again, and went again. The view never finished and nothing reported it. Trim by who is still waiting for it, and watch `APP.pyramid().left` reach 0.

### 7.117 Sharpness measured against an unfinished reference reads as good

The first run of the zoom test looked excellent because the "finished" picture it compared with was stuck too. Check that `left` is 0 in the reference. In the hidden pane the frame clock also stops between calls, so a pause between steps reads as a slow frame, and the quality governor may lower the resolution between two pictures: pin `state.quality` to `full` first.

### 7.118 A weight raised to a high power falls under its own floor

The pieces of ice are mixed by weights to the sixteenth power, and between three pieces the largest weight can be 1e-8. The sum began at 1e-6 to avoid a division by zero, so there the mix came out dark: soft blots at every zoom, on all ice, that looked like a fault in the pictures. Keep the floor far below the smallest honest sum.

### 7.119 A mean over a coarse cell hides what lies beside a coast

`icySea()` reads the ice map in cells of five degrees. A cell half on Alaska and half on the frozen sea has a mean below the edge of the ice, so one tile in the pack had no picture and showed blue threads. When a coarse map answers "is there any", read it with a margin.

### 7.120 One constant in two files

`ambient.html` carries its own `SHEET_V`, `IMAGERY_V` and `FIELD_V`. They stayed at 3.36 through two releases, and a browser with the old sheets in its cache kept them. `build_site.py` compares the two files now.

### 7.121 A shader that was never registered draws red

`check_shader.py` writes `shaders.js` from its own list of files. A new shader that is not in the list is `undefined` there, and three.js draws its default red material without an error. The sky map was plain red, which read as "land everywhere, no rain", and nearly all clouds vanished.

### 7.122 A build empties docs/fields first

`build_site.py` deletes `docs/fields` and copies `web/fields` over. A script that works in `docs/fields` at that moment loses files. `drift_fit.py` works in `web/fields` and swaps each file in whole.

### 7.123 A pass in the middle of a frame must hand the target back

`_mvDrift()` drew a map while the frame's own target was bound and left its own there. The globe went on drawing into that map: the picture stood still or went black while the clock ran on, with no error. Anything called from `bindTextures()` restores the target and `autoClear`.

### 7.124 A first draw uploads its pictures

A pass that reads an 8 MB height map nobody had drawn yet stopped the frame for up to 340 ms. During playback a neighbour's maps wait for the upload queue (`_mvDrift(k, true)`).

### 7.125 A page asked for by nobody is taken at once

`_pageFree()` frees first what is stamped neither `nd` (needed) nor `sp` (spare) for the present view. Tiles put on the list without a stamp were drawn, freed for the next, and drawn again, for good: the card ran flat out and the view never finished. Whatever goes into `want` gets a stamp.

### 7.126 A hidden pane freezes by itself

In the Mac's hidden browser pane a page with one plain drawing of 3 ms a frame stood still 8 times in 38 s, up to 2.6 s. The worst frame of one run there says nothing about the app; the middle one, the 95th percentile and a second run do.

### 7.127 A coarse noise with a hard edge shows the plate seam

`matDir()` jumps at a plate boundary, and a threshold on it draws the boundary's raster as a staircase. `seamNoise()` reads both plates' frames and mixes them.

### 7.128 The browser's word on the machine is not the machine

`navigator.hardwareConcurrency` and `navigator.deviceMemory` may be capped or made up by the browser (Firefox and its kin with fingerprint protection, Brave, Safari). Nothing that sets quality or speed may rest on them alone. Use `MACHINE` and the probes.

### 7.129 A key that lists what has loaded restarts the work with every file

If a cache's key changes when an optional input arrives, the work is thrown away once for each input. Wait for the set, then begin.

### 7.130 The shelf-distance field stops at -24.9 km

`uShelf`'s distance has a floor, and the whole open ocean sits on it. A band chosen as "beyond the shelf edge" without a lower limit takes in every ocean: canyon pieces covered the abyss like hair until the band was closed at both ends.

### 7.131 After a lost context, a texture made from a closed bitmap comes back empty

three.js uploads its textures again when the browser gives the context back. A bitmap closed after its first upload has nothing left to give, and the slope maps came back as zeros, which read as the steepest slope there is: dark ragged patches over the sea. Drop such textures in `webglcontextlost` and load them again in `webglcontextrestored`. Test with `WEBGL_lose_context`.

### 7.132 Fine grain needs the level of detail of the thing it is laid on

The library grain was faded by the level of detail of the tile (`uLod`) while its own maps are 3 levels finer, so it never appeared in close views and the sharp sheets looked soft. Use the level of the map that is read (`uFlod`).

### 7.133 Buffers on the move are what stops the page

Sending an ArrayBuffer to a worker and back counts as memory given up and taken again, and enough of it makes the browser stop the whole page for 0.2 to 0.5 s to clean up. The profile shows it inside whatever function happened to run, a different one each time. Ninety parcels of 3.4 MB did it; forty of 2.2 MB rarely do. Keep pools bounded, and time a page that has been in use for minutes: a fresh one hides both this and any pile-up.

### 7.134 A choice made a piece at a time shows the piece

Real ground is laid in round pieces about 90 km wide. Any two-way choice made by a piece's own random number (forest or stone, dark or pale) prints discs of that size wherever both are likely. Make the choice by the pixel, and keep the means of pieces that lie side by side close.

### 7.135 WebAssembly can be missing

Browsers under a company policy or a lockdown mode have no compiler: no WebAssembly, and plain JavaScript fifty times slower. Whatever a view needs before it can be shown must not wait for heavy work in a worker.

### 7.136 What a queue points at can be gone when it runs

Tiles are asked for one by one and drawn together at the end of the frame. A tile of the finest level stands on its parent's ground, and up to 3.42.1 a parent could be let go in between, to make room for another: its children came out bare, as pale or grey squares, and stayed. The same rule could also starve a view for good: parents thrown out while they were being cut lost their ground on arrival and were asked for again, so half a view stayed coarse (463 of 850 tiles, 220 Ma at zoom 1.3). It takes more than 90 parents asked for in one frame, which a view at zoom 1.3 on a large window does and a short test at 1.16 did not. With `PYR_DEEP=16` typed into the page it shows at once. Room is now made only from what the pass has not asked for, and the batch refuses a land tile without ground.

`audit_advection.py` still measures the arithmetic of 3.39 and earlier. `drift_fit.py --dry` measures that of 3.40.

### 7.137 A place blended from two plates has square corners where three meet

Whatever is drawn from the two heaviest plates at a point changes pair along straight lines near a triple junction. Fine grain hides that, a large plain shape such as a sand sea shows it as a square corner. Let large shapes fade where the two weights are close.

### 7.138 Stripes on a swinging axis draw fingerprints

Bands across a direction field are only straight if the field is. In Nevada the remembered axis swings from 33 to -36 degrees within a few hundred km, and the ridges closed into rings. `belt_memory.py` measures how well the direction agrees with itself over two cells and forgets folds where it does not. Over four cells the same test also wiped out the Zagros, the Atlas and the Cape.

### 7.139 A distance that tells plates apart must scale with the map

`mvRead()` compares the four points round a place. Neighbours on the diagonal are 1.4 times as far apart to begin with, and a coarser map (weak machines use half the size) starts out past any fixed limit. A limit in kilometres turned stretched ground into a grid of cells. Test derivatives over more than one cell of the map they come from, or the cells show.

### 7.140 In the ground shader's frame y runs south

`dirFromUv()` gives directions whose y points to the SOUTH pole, so `Eax` points west and `Nax` south, and true latitude is `-asin(sdir.y)`. A pattern without a direction does not show it. Wind, dunes and light do: each hemisphere had the other's dune lines until 3.44.

### 7.141 A comment on a one-line block swallows what follows it

Much of FRAG is long lines. A `//` put after the first statement of a line switches off the rest of it, the shader still compiles, and `check_shader.py` is content. The craters lost their shading that way. Put the comment at the end or start a new line.

### 7.142 Two keyframes, two sets of rows

The stack holds six maps in one texture, and the second keyframe's reads are written out by hand in places. One had the wrong factor (0.5 for 0.25) from 3.38 to 3.43, and showed only as relief that changed toward the end of an interval. Read a band through its own function for both.

### 7.143 Lines of equal distance close into rings

Rift cliffs were drawn along lines of equal distance to the rift. At a rift's end and between two rifts those lines bend back and close, and at 20 Ma East Africa carried black rings and squiggles. The distance grows at its full rate only beside a rift, so the length of its gradient (`gl`) now fades the cliffs out elsewhere.

### 7.144 The stand-in must be made the way the real thing is

The world sheets were baked by one path (the shader over a flat picture) and the close ground drawn by another (cut, then laid with real ground). Each release improved the second, and the gap between them grew until loading looked like a change of planet. What stands in for a picture has to come out of the same pipeline.

### 7.145 A queue that waits in shares waits many times

Ninety parents at a time may hold ground for their children, and a tile with a coast waited 0.9 s for the sea floor before it was drawn. Each ninety started its wait when its turn came. Ask for everything a view needs when the view is known, and let the clock run once.

### 7.146 A limit in the map's own cells is a stencil

Relief from the 10 km map, used as a hard gate for sand, cut a block with straight sides out of a sand sea (180 Ma, 17 W 37 S). The gate thins the sand in rags now, and the carved slopes decide the rest. The same holds for any threshold on a coarse map: give it a noise about as wide as its cells.

### 7.147 A list cut to length after its members are marked

`_pyrSpare()` marked every tile it looked at as wanted and then cut the list to the room there was. A tile past the cut was
never made, and still kept its page, since wanted tiles are not let go. After some zooms (1.20 to 1.16 over 12 E 40 N) no
page was free and the globe never came to rest; with a small stack the view itself could stay unfinished. A tile is marked
only when it is on the list. Found by reading the code from outside (Astra, 3.45); pictures never showed it.

### 7.148 Waiting for something nobody asks for

The small maps of an age are copied into one stack and their own pictures may then be let go. `coreResident()` still
looked for the ice map's own picture, and while a neighbour stood in nobody sent for it, since its file had been settled long
ago. So a step back to an age seen before stood on a still for the six seconds of `CORE_PATIENCE`, and playback braked at such
edges. A test on a fresh page never meets it, because nothing has been let go yet. A wait has to name what it waits for and
ask for it itself; `_inStack()` counts a map that lives on in its stack as here.

### 7.149 `map` on an array

A sparse list with its own `map` property stops being an array that anyone can `.map()`. The lattice's store is `.lazy`.

### 7.150 Weather worked out from the clock alone

A storm that is a function of place, clock and age has no memory: wherever a threshold is crossed it is there or gone in one frame, and a jump in age re-deals them all. What should be born and die needs a state that is carried from frame to frame.

### 7.151 Noise carried by a wind that differs from place to place

Fine detail looked up at "where this air came from" is drawn out a little more every second, and after a minute it is hair. Give it a short life and change two of them over.

### 7.152 One fetch from the card a tile

Each `getBufferSubData` makes the page wait for the card, and the wait is long while the card is drawing: 0.8 ms a tile in playback against 0.2 ms at rest. A test on a page at rest hides it. Fetch several tiles at once.

### 7.153 Noise drawn out along a direction

Averaging noise at steps along a flow makes lines only when the step is shorter than the noise's own cell. A longer step makes a row of beads.

### 7.154 One value a place, for a thing larger than the place

A property that belongs to a whole object (the kind of a lake) read from noise at the pixel is right while the object is smaller than the noise. In a larger one it changes inside it, and a threshold makes the change an edge. Ask how large the object is and hold the value as it grows.

### 7.155 An old age's ground laid over a new one

After a long jump in time (145 to 105 Ma) the old tiles stay for some seconds, and where the coast rules take them away the new sheet shows through the outline of the old lake. It looks like a fault in the lake. Before hunting one, wait for `_pyr.ref.age===state.age&&_pyr.left===0`.

### 7.156 A bend as wide as what it bends makes smoke

Noise read at a bent place turns blocks into tongues, until the bend folds the coordinate over itself: then it is marbled paper. Three bends of 0.35, 0.83 and 0.71 (size times frequency) did that in the shallow seas of 170 and 420 Ma; 0.35, 0.37 and 0.32 do not. It can be seen in a few lines of numpy, before any build.

### 7.157 Two limits on how far ahead

One part of the page orders maps six keyframes ahead, another calls everything past four stale. Both are sensible alone, and together they decode the same maps for ever, with no error anywhere. A limit on how far ahead to look belongs in one function that both ask.

### 7.158 A closed bitmap still has to say it is there

`e.bm` means "decoded" in a dozen places. Setting it to null after the upload would have set off a decode in each. Leave something in its place with the same width and height, marked `gone`, and drop the whole entry when the context is lost.

### 7.159 One piece for a whole kind of country

A piece of real ground with one plain figure in it is recognised the third time it is seen. Every kind needs several pieces, or pieces with no figure. The check is a flat place drawn 100 km wide for every kind and both climates, nothing else in the picture: the faults of 3.46 were plain in that and in no view of the globe we had taken.

### 7.160 A browser without WebAssembly is also slow at everything else

It has lost its compiler, so all of the page's own code is interpreted. Work moved to the card helps twice there. Chrome started with `--js-flags=--jitless` behaves the same.

### 7.161 A wait does not go away when its cause does

With reads off the page's back the uploads wait for the same full card. What a change gains is the frame time, never the wait it removed.

### 7.162 One name, two meanings

`_pyr.noRoom` meant "the card refused the stack of pages". 3.49 used the same name for "every page is taken just now", reset in every frame. It did no harm by luck. Search the file for a name before giving it.

### 7.163 Two things in one plane need a mark that survives smoothing

Colours here and slopes there, in one texture read with a linear filter, give nonsense along the border, one cell wide: too thin to see in a picture, plain in a list of cells by colour. Put which-is-which into a channel of its own and trust only its ends.

### 7.164 A frame grabbed after the page's own draw lies

The tile pass leaves the shared time mix at 0 when it is done, and the page's own draw sets it again. A canvas grabbed after an extra draw of one's own showed the coast of the wrong keyframe in 4 of 10 frames, and a first count of second coasts was worthless. Grab inside the page's draw.

### 7.165 A speed gain measured while something else runs is not one

3.56 first measured a quarter faster than 3.55. Other work on the Mac had slowed the runs of the old version; on a quiet machine the two were equal. Compare in turns, old, new, old, new, and look at what else runs.

### 7.166 The ground that stays, and the frame before (3.56)

- `A.done` belongs to the frame before: never act on it in the frame in which the view changed.
- `_refs` also holds ground outside the view, and all of it counts as seen. Only the ground whose id is in `A.stay` may end the stay when it loses a page.
- The land-flag target is two-channel (RG). With one channel the share of a tile's own colour is lost and risen land turns blue.
- `uStrict` is close to 0 near a tile's own age, so a rule multiplied by it is half on for the first few Myr.
- A test of stopping has to play for 10 Myr first: after a short run the old resting ground is still on the screen and shows a change that is not there.

### 7.167 River arms live in an extra chunk of a picture file (3.57)

Each `*_d.webp` carries an `ARMS` chunk. Opening such a file and saving it with any image tool drops the chunk with no message: the rivers then end short of the sea again. Copy and serve these files byte for byte.

### 7.168 Two steps that may run once only (3.57)

`ice_field.py --refresh-present` takes the 3.56 map; a second pass moves the glaciers again. `cloud_seam.py` takes the original cloud picture.

### 7.169 A tint has a brightness of its own (3.57)

The first rust colour halved the brightness of the ground, until its own brightness was divided out.

### 7.170 One tile decides where a river forks (3.57)

Tiles that each look for the fork come to different answers at their common edge. The tile that holds the fork decides, and its neighbours and children take the answer.

### 7.171 `web/fields` is empty in a fresh clone (3.57)

Copy `docs/fields` there before world pictures are made, or they come out without rivers and ice. The quality for the 8192 pictures is 78.

## 8. Sources

| role | source |
|---|---|
| Plate topologies | Merdith, A. S. et al. (2021), *Earth-Science Reviews* 214, 103477 · Zenodo 4485738 · CC-BY 4.0 |
| Feature-track rotations | Scotese, C. R. (2016), PALEOMAP Global Plate Model `m15g60_v2d3` · in `Scotese_PaleoAtlas_v3` · CC-BY 4.0 — the PaleoDEMs' own frame |
| Paleo-DEMs | Scotese, C. R. & Wright, N. (2018), PALEOMAP PaleoDEMs · Zenodo 5460860 · CC-BY 4.0 |
| Present plate motions | NNR-MORVEL56 (Argus, Gordon & DeMets, 2011) |
| Present boundaries | Bird, P. (2003), PB2002 · *G³* 4(3) |
| Sea-floor depth | GDH1 plate model (Stein, C. A. & Stein, S., 1992, *Nature* 359, 123–129); von Kármán roughness model for abyssal hills |
| Future climate | Farnsworth, A. et al. (2023), *Nature Geoscience* 16, 901–908 |
| Solar model | Gough, D. O. (1981), *Solar Physics* 74, 21–34 |
| Impacts | Impact Earth database (Osinski et al.) and Schmieder & Kring (2020) |
| Intervals | ICS chart v2024/12 |
| Clouds | NASA *Blue Marble: Clouds* — NASA/Goddard Space Flight Center, image by Reto Stöckli; `cloud_combined_8192.tif`, published 11 February 2002, a multi-day composite; reduced to `web/imagery/nasa-clouds-4096.jpg` (provenance and hashes in `nasa-clouds.json`); usage per science.nasa.gov/earth/faq |
| Storms | NOAA GOES-R series ABI, Level 2 cloud and moisture imagery, bands 3 and 13, sixteen tropical cyclones 2018-2024; public domain; scans named in `web/imagery/storms.json` |
| Real ground | ESA WorldCover Sentinel-2 composite 2021, thirty-six places of 256 km; contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium; CC BY 4.0; places in `web/imagery/ground.json` |
| Real ground, closest | ESA WorldCover Sentinel-2 composite 2021, thirty-six places of 31 km at 60 m; contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium; CC BY 4.0; places in `web/imagery/close.json` |
| Sea floor, today's crust | GEBCO Compilation Group (2024), GEBCO 2024 Grid, doi:10.5285/1c44ce99-0a0d-5f4f-e063-7086abc0ea0f; public domain; read from the open copy on source.coop; slopes in `web/imagery/floor_*.webp` and `web/floor/` |
| Ground colour | ESA WorldCover Sentinel-2 composite 2021, 179 places averaged over squares of 28 km, in `build/ground_color.npz`; contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium; CC BY 4.0. The display curve was matched to Google Earth pictures by eye and by 17 samples; no such picture is shipped |
| Real deserts | ESA WorldCover Sentinel-2 composite 2021, twelve places of 600 km; contains modified Copernicus Sentinel data [2021] processed by ESA WorldCover consortium; CC BY 4.0; places in `web/imagery/desert.json` |
| Salt and coal beds | Cao, W. et al. (2018), *Geological Magazine*, after Boucot, A. J. et al. (2013); places and ages read by `rock_map.py` and `record_rain.py`, table not included |
| Rock of today | Hartmann, J. & Moosdorf, N. (2012), Global Lithological Map (GLiM) v1.0, half-degree grid, doi:10.1594/PANGAEA.788537, supplement to *G³* 13, Q12004; CC BY 3.0; smoothed and carried back in `web/fields/*_g.webp` |
| Salt, coal and glacial beds | Cao, W. et al. (2018), *Geological Magazine*, supplement on earthbyte.org, after Boucot et al. (2013). The salt beds place the pans; all three check the climate. The table states no licence and is not passed on |
| Real ice | Sentinel-2 L2A scenes 2022-2023 from the open sentinel-cogs bucket on AWS, sixteen pieces; contains modified Copernicus Sentinel data [2022-2023]; scenes in `web/imagery/ice.json` |
| Real ridge spacing and slope | Copernicus DEM GLO-90, six ranges, used only to fit and check the carving; © DLR e.V. 2010-2014 and © Airbus Defence and Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA |
| Storm size | Chavas, Lin, Dong & Lin (2016), *J. Climate* 29; Lu & Chavas (2022), arXiv 2108.08496; Stansfield & Reed (2021), *JGR Atmospheres* 126; Wang, Chavas & Schenkel (2025), *PNAS*; day length: Mitchell & Kirscher (2023), *Nature Geoscience* 16 |
| Sand from orbit | Sentinel-2 composites of the real-ground places above, averaged to 1 km, for the tone, grading and edges of sand seas |
| Today's coastline and shelf | Natural Earth 1:10m land, minor islands and 200 m isobath; public domain; rasterised in `build/present_coast.png` and `present_shelf.png` |
| Illustrations | PhyloPic — CC0, Public Domain Mark or CC-BY only; contributors credited individually |
| Software | pyGPlates / GPlates; three.js + GLSL |

---

## 9. Known limits

- **Deep time and deep future are interpretive.** Pre-540 Ma and future frames are authored reconstructions — real cratons rotated into supercontinent fits. Treat this as a visualisation of the published record, not a precise map.

- **Palaeozoic longitude is a choice, not a measurement, and a residual against another reconstruction is EXPECTED.** Palaeomagnetism fixes palaeolatitude and orientation and says nothing about longitude, so before ~175 Ma — where the oldest sea floor and its magnetic stripes run out — every published model picks its own. Measured against Deep Time Maps (Blakey), an independent reconstruction: 5° mean |Δlon| over 0–100 Ma, 12° over 100–260 Ma, and **73° over 260–525 Ma, reaching 146° at 500 Ma**. Scotese's own model moved by up to **60°** between its ~2000 and 2016 editions. Latitude agrees throughout — land-versus-latitude correlation 0.87–0.97 across 400–525 Ma — which is the signature of a one-dimensional uncertainty. Chasing the residual to zero is the wrong goal; part of it can also be a true-polar-wander correction present in one model and absent in another.
- **The synthesised spreading network is plausible, not surveyed.** The pattern is real; the particular line is not. Same standing as the modelled rivers.
- **So are a deep-time range's valleys and massifs.** The baked relief (§5.10) puts back the form Scotese's smooth envelopes leave out -- an asymmetric wedge, a stream-power drainage network under the age's own rainfall, amplitudes and distributions matched to real belts of the same height and slope -- for every upland older than 55-70 Ma; no particular valley, pass or peak in it is a claim about the Palaeozoic. Where a range stood, how wide and how high over a few hundred kilometres is still the PaleoDEM's; the crest is moved up to ~80 km toward the foreland. The thrust sheets and sub-belts that make a range linear (3.14) are laid on the strike of the envelope and match real belts' linearity by band (coherence 0.43/0.44/0.51 against 0.38/0.44/0.53); their vergence follows the foreland the reconstruction implies, and no particular sheet is a claim either. The future's collision ranges are one step further out: their geometry comes from where the rigidly rotated groups overlap, which is the same kinematic input the domes had, drawn as an orogen instead of a lump.
- **41 tracked labels** still sit on the wrong medium for more than a third of their span, down from 62 before the frame switch. The old root cause — a Merdith-vs-Scotese frame mismatch patched with a rigid global longitude shift — is gone; tracks now use Scotese's own rotations, so the mismatch is zero by construction. What remains is a different and smaller set of causes: about a third of them are submarine **plateaus** (Ontong Java, Manihiki, Agulhas, Broken Ridge, Mascarene, Kerguelen) where "wrong medium" means the audit expected land and the feature is genuinely a drowned plateau, and most of the rest are terranes below what a 20 km grid resolves.

- **A small block in a shredded region is below the grid, in any frame.** The Rhodope Massif is the worked example: nine anchors *inside the same massif*, all assigned the same plate, score anywhere from 0.15 to 0.92 on the medium test under **either** rotation model. The spread is the measurement — the answer depends on which texel you land in, not on the reconstruction — so its residual is recorded rather than tuned away.

- **Four labels are authored at coordinates that are water today**, which the plate tracker refuses: **Gulf of California**, **Red Sea Rift** (both rifts that have already opened into sea), **West Antarctic Rift** (below sea level under ice) and **Kerguelen Microcontinent** (a drowned plateau). Since 3.24 `label_place.py` carries them on the crust under them (`WET_OK`), so they do move; the build still lists them under "labels left untracked" because that message comes before it.
- **The oldest ocean crust is capped at 190 Myr, and one basin is probably older than that.** `MAX_CRUST_AGE = 190` is right for the world's ocean floor: everything older has been subducted, which is why the Pacific has no Jurassic floor left. The exception is the deep **eastern Mediterranean** — the Ionian and Herodotus basins may be surviving **Palaeozoic Tethyan floor, 270–340 Ma**, trapped behind the closing of Tethys rather than consumed with it. If so it is by a wide margin the oldest ocean crust on Earth, and this model draws it at 190 Myr like everything else, so it comes out a few hundred metres too shallow and with the wrong fabric age. The dating is contested and the basins are buried under kilometres of Messinian salt, which is part of why. Recorded rather than special-cased: one basin's disputed age is not worth a branch in the depth law.

- **The late Ediacaran draws too little land ice, and that is the price of one reference frame.** `ice_audit` wants 2-10% of land under ice at 570 Ma, for the cool interval after the Gaskiers glaciation; the model draws **0.3%**. It is not the ice model. Pinning the generated Precambrian world to PALEOMAP at the handoff -- so that Siberia and Laurentia stop drifting away from their own names (section 7.14) -- also adopts PALEOMAP's Ediacaran latitudes, and they are tropical: at 570 Ma **60% of all land lies within 30 degrees of the equator and only 7% above 60**, against 46%/16% at 545 and 42%/16% at 650. There is barely any high-latitude land to freeze. The literature figure assumes continents further poleward than this frame puts them. Warming the ice threshold until the number matched would be a compensating error hiding a geography disagreement, so it is recorded instead, and `audit_all` allows exactly this one finding.

- **Past trenches are one reconstruction's subduction zones in another's frame (3.17).** The trench lines are Merdith's, carried into PALEOMAP's frame on their overriding plate and snapped to the foot of the nearest margin slope within 450 km; where the two models disagree about a margin's position by more than that, or a line runs in open ocean, the trench is drawn at the line with an arc the PaleoDEMs never had. The Phanerozoic overlay is rubber-sheeted, not re-modelled: 18% of its trench vertices still fall on land (24% before), most in the Palaeozoic, and 530-540 Ma is worse after the reframe than before (the two models' Ediacaran-Cambrian geographies differ too much for a smooth sheet). The Precambrian overlay is the craton model's own and has no oceanic plates, so a supercontinent that moves as one shows only its peripheral trenches.
- **The future engine has no subduction of its own (3.16).** Ocean floor persists wherever its plate carries it and is only outranked where plates overlap -- continents over oceans, oceans over the Pacific's floor, which goes down at every trench round it -- so a closing ocean disappears at the medial line of the overlap rather than at a trench, and the overlay draws a mid-ocean convergent edge only where no active margin faces it. Collision zones keep a few sheared remnant basins where the crust they carried was as much sea as land (the Asia-Australia belt at +250 most of all). The storyline is one reading of Scotese's 2018 stages, with slower approaches in places (East Antarctica reaches Australia and Sumatra near +195, not +150); like every projection past ~50 Myr it is reasoned, not forecast.
- **Hotspot chains are generic**, smeared along plate motion, rather than modelled per plume with an explicit island-formation-and-subsidence history.
- **The biota cards are composed from a registry, and these are their limits.** (The three-tier panel — exception-curated → province assemblage → global list — is gone; §5.6.) All 38,036 card-ages pass the gate, which means no organism is outside its lifetime, its crust or its declared range, and none is under the wrong body form. It does not mean every card is the best card:
  - *Depth is uneven, and measured.* The registry holds 1,943 taxa (1,565 before 3.17's 378 regional genera). Class- and order-level entries on marine cards, measured by `build/measure_generic.py` on the shipped `life.json` (marine slot-ages; the 3.7–3.8 figures used an unrecorded counting and are not comparable): 20% of Cenozoic, 25% of Mesozoic, 25% of late Palaeozoic (28% in 3.8), 22% of early Palaeozoic (38% in 3.9), 38% of Precambrian (51%) — the Cryogenian and the small-shelly interval, where the record itself is thin. The curated record's own class-level names ("Ammonoidea", "Fusulinida") are replaced by genera where the registry has them at home there (`taxa_src/upgrade_curated.py`, re-run after any batch): class-level curated slot-ages 6,188 → 2,840; what remains is mostly the Tonian oceans' acritarchs and cyanobacteria and the vent Archaea, which are the honest answer. The earliest Cambrian shelf (541–521 Ma) is one list on every continent, because the small shelly fauna was. Cenozoic and Mesozoic land are well served; Ordovician–Silurian land is cryptospore crust by design.
  - *Region codes are block-sized now, and still coarse.* East Asia is four codes (North China, South China, Indochina, Sibumasu), Australia two (east, west), Europe two (`eu-n` Baltica–Avalonia, `eu-s` the peri-Gondwanan south: Iberia, France, Bohemia, the Alps, Italy, the Balkans) and eastern North America two (`na-e` the Laurentian craton, `na-av` the Avalon and Carolina terranes), with the old codes as aliases. The Europe line is approximated (the Rheic suture at 50°N, the TESZ as a step across Poland); within `eu-n`, Avalonia and Baltica were 30° apart until the Silurian and share a code, so Baltica's endemics carry `avoid`; Mongolia shares `as-ne` with North China. About 540 taxa carry a finer `box`, `avoid` list, sliced latitude band or dated habitat; the rest are as precise as their code. The placement listing (`audit_biota.py --placements`) has been read at thirty-four ages, every 10–25 Myr from 0 to 600 Ma; it is the check that finds what no rule can, and it must be read again after any large registry change. A box is not consulted on an ocean card (an ocean has no footprint), so a coastal species gets its basin's code and nothing else.
  - *A label is a point with a reach.* Long or irregular features (the Cordillera, the Central Asian Orogenic Belt) are approximated by an ellipse round one coordinate.
  - *Twenty-six body forms are hand-drawn* (belemnite, conodont, blastoid, bryozoan, horn coral, rudist, stromatoporoid, zosterophyll, progymnosperm, astrapothere, embrithopod, mesosaur, ostracod, uncoiled ammonite, bamboo, Namacalathus, agnostid, and the nine from 3.6) because no silhouette library holds them. They name the group at 46×31 px; they are not specimens.
  - *Ocean-island deep time is inference.* The Seychelles have no fossil record; their 3–62 Ma cards show the lineages phylogeny says were aboard and print a note saying so. Kerguelen's Miocene conifers are from wood in its lavas; its fauna then is inferred.
  - *A label is a point with a reach, and the future has forelands it never had.* The fifty future keyframes' foreland fields are baked from the synthesised belts, like the rest of the future series: illustrative.

- **Eleven curated localities are flagged `exception`** and the province model must never speak over them — Solnhofen, the Zechstein, Muschelkalk and Nama seas, the Messinian salt basin, the Paratethys, Lake Pannon, the Mid-Atlantic Ridge and East Pacific Rise vent faunas, the Beringian steppe-tundra, and Wallacea. Being atypical for their province is the entire point of each. `audit_curated_biota.py` checks the flag against a reading of the name, so a new curated entry has to declare itself.

- **We and Blakey agree about how much continent there was, and disagree about how much of it was dry.** This is the honest shape of the two largest remaining disagreements with an independent reconstruction, and they turn out to be one disagreement. At 525 Ma our land is 10.1 points below his — the biggest single-age gap in the whole audit — but **land plus shelf agrees to 1.0 point** (31.7% against 32.7%). Same continents, different shoreline. From 360 Ma back the same thing shows as us drawing 3–11 points *more* shelf sea than he does. Our own Cambrian series is smooth and tracks our eustatic curve (18.6% land at 540 Ma → 16.6% at 525 → 17.2% at 500), while his drops eleven points in 25 Myr against his own neighbours — so where the two differ at 525 Ma, the anomaly is not on our side. Recorded rather than tuned: this is two published reconstructions disagreeing about flooding, not a defect.

- **Present-day biota**: 110 labels carry a curated list; every other present-day card is composed from the registry for its own crust, habitat and latitude.

- **The climate solve runs dry over highlands and the monsoon; the present day is anchored to observation instead (3.16).** Against 67 sites the solve alone ranks at Spearman 0.644 at 0 Ma (the Columbia Mountains 0.024 against a real ~0.30, the Ganges 0.03-0.12, the Himalayan crest 0.000). The orographic strip that causes it is the lever that keeps Pangaea's interior dry, a trade the user chose (`audit_biomes.py`, 2026-08-09); a physical orographic mode (`render.OROG_MODE`) wets Pangaea from 17% to 58% above 0.2 and is not shipped. The rain anchor (§5.13) corrects the present and fades out by 35 Myr (anchored: 0.988), so from ~35 Ma back and ~+35 Myr on the dry bias over highlands is the model's own.

---

## 10. Where the ocean model stands

The sea floor was rebuilt onto crustal age in July 2026. What that fixed, and what it did not:

**Fixed.** Fabric orientation everywhere (isochron tangent rather than present-ridge distance). Fracture zones that persist, because an age offset travels with the crust. Depth by basin, from real age. Abyssal plains with sharp edges, from a sediment thickness that competes against the relief it buries. A seamount population instead of smeared streaks. Far-field marbling, which was a modulation index above 1 — the perturbation's gradient exceeding the carrier's, crossing over at 13° from the axis.

**Fixed in the July 2026 reference round** — the round measured against the Google Earth frames rather than tuned by eye. The measurements are in §7.2, §7.4, §7.5 and §7.6; the outcomes:

| | before | after | reference |
|---|---|---|---|
| ocean RGB | 22 · 58 · 84 | **37 · 46 · 95** | 37 · 46 · 95 |
| R/B · G/B | 0.27 · 0.70 | **0.39 · 0.48** | 0.39 · 0.48 |
| saturation | 0.741 | **0.608** | 0.617 |
| mean luminance | 54.8 | **59.2** | 59.4 |
| energy below 12 km | 12–24% | **2.9–3.3%** | 2.4–5.7% |
| energy 12–30 km | 13–27% | **16–27%** | 32–41% |
| local grain coherence | 0.32–0.39 | **0.49–0.55** | 0.40–0.50 |
| spurious bright blobs, one frame | 892 | **3** | — |
| elevation grid | 1024×2048 | **2048×4096** | — |
| `_e` across 251 keyframes | 18.4 MB | **57.4 MB** | — |
| all fields | 94 MB | **145 MB** | — |

Frame time is unchanged (67.7 ms against 66.6–67.3 for the previous shader, at 1400×900 and 1.6 km/px, measured on an idle machine — earlier readings taken while a reskin was running are not comparable). The abyssal fractal dropped from five octaves to three, which paid for the third grain order: its 15 km and 7 km terms had weights of 0.07 and 0.02 because `licGrad` owns that band now, and they cost six noise evaluations per fragment to contribute almost nothing.

The colour change is the one worth restating, because it was a wrong *model* rather than a wrong value. The old ramp interpolated between three different hues with depth. Binning the reference's ocean by luminance shows it does nothing of the sort: from the 1st to the 75th percentile its R/B holds at 0.37–0.41 and G/B at 0.46–0.52 while brightness rises 40%. It is **one colour, shaded** — which is also the physics, since below the photic zone nothing reflects off the floor and all you see is the water column's own attenuation. A hue ramp with depth is a cartographic convention, not an appearance.

The same argument fixed the shelf: bright shallow water needs a bright *floor* as well as a shallow one, and bottom return is exponential in depth, not a smoothstep from 850 m. Under the old ramp every seamount summit within half a kilometre of the surface was painted shelf-blue — 228 of them in the open ocean at 0 Ma.

Being exponential, though, it then has to be fed a depth the grid can support: `exp(z/70)` changes seventeenfold between 100 and 300 m, and the shipped field carries 206–303 m rms of texel-scale content in exactly that band. So neighbouring shelf pixels landed on wildly different parts of the ramp, and the palette drew a dark speckle inside pale blue around every margin. The colour now follows the **regional** depth (this pixel against the four taps eight texels out, already fetched for the dequantisation) and fades back to the true value above 40 m, where the surf zone and the reef flats want the ramp sharp. Relief still comes from the hillshade — this only stops the palette reporting detail the data does not have.

**A fifth instance, and the one that finally explained the seamounts.** The concentric rings on every cone were never quantisation — they are finer than a texel, which no 8-bit terrace can be. They were the **submarine-canyon system**, whose gate was "tilted ground between 200 m and 3.5 km" and therefore fired on every seamount flank; and because the canyon domain subtracts DEPTH as its potential, on a cone — where iso-depth lines are circles — it drew the depth contours. A canyon is cut by turbidity currents carrying sediment off a continental shelf, so the test is whether there *is* a shelf above the slope, and the four wide taps answer it directly. Its probe was also stepping a fixed angle rather than a fraction of a noise cell, so `k1` and `k0` were decorrelated samples and `abs(gully)*1.15` could exceed 1 — driving the colour negative and printing the hard black band along every margin.

And a fourth instance of §7.4, found by checking the Cryogenian: **the sea-floor normal was shading pack ice**, so at the snowball peaks the whole world was embossed with the abyssal fabric of the ocean beneath it. Pack ice is a raft; the visible surface owns its own normal. Grounded ice over shallow bedrock — most of Antarctica — still takes the relief under it, because there the relief *is* the surface.

**Fracture zones, and the channel that was not needed.** A real chart's abyssal-hill provinces are bounded by fracture zones and change character across each one; ours ran continuously across every scar, which was most of why the ocean read as one uniform field rather than a set of terrains. The obvious fix is a fourth channel on `_o`, and it is the wrong one: **the signal is already in the R channel**, because a fracture zone *is* an age offset. Stepping along the isochron and differencing the age spikes on a scar and is near zero elsewhere — the same computation `oceanage._derive` does in the pipeline, for eight texture reads and no extra bytes.

Two corrections were needed, both found by painting the detector's own output over a region with textbook scars:

- Scaling against the *assumed* spreading rate lit up every continental margin and almost no scars, because the analytic rate presumes 30 km/Myr everywhere and anywhere spreading was slower the ordinary gradient exceeds it. Measure the real denominator.
- It then traced the ridge axis, because the denominator is a symmetric difference across the isochron and at the axis age is a minimum — the samples come back equal and the ratio diverges. Floor it, and fade the detector in past a couple of degrees, where a fracture zone stops being an active transform and becomes the frozen trace this is for.

**But the limit was the age grid, not the channel.** Rendering the fracture-zone field over the equatorial Atlantic at 512×1024 against 768×1536 settles it: the coarse grid shows the ridge trace and essentially nothing else, the fine one shows the Romanche–Chain–Vema family as the long continuous parallel scars a chart has. A fracture zone is a step a few tens of km wide, and a 39 km cell smooths it away before anything downstream can see it. `seafloor.py` now asks `oceanage` for 768×1536 — 4.8 s a keyframe once the one-time pyGPlates load is paid — which sharpens the baked troughs as well as the shader's test for where the fabric should break.

**Fixed in July 2026: the plumes were in the wrong places, and it was not a texture problem.**

`seamounts.field()` placed its 34 plumes by **hashing a seed** — `_h(seed, p, 11)` for the latitude. The mechanism was right (a chain is the locus of volcanoes born at a stationary plume and carried off on the plate) and every location was invented, so the single most *organised* feature of a real ocean was the one thing the map put in the wrong place. Hawaii, Louisville, Ninetyeast, Walvis, the Emperor seamounts: all absent, and a scatter of imaginary chains instead.

The fix is a catalogue, not a noise function. `hotspots_cat.py` bridges the 53-plume table in `Deep Research/modeling/hotspots.py` into the seeder, and one line of physics does the rest:

```
summit_depth = (ridge_depth − edifice_height) + 0.350·√(edifice age in Myr)
```

An edifice's summit sits at an **absolute** depth set by its own age, so its height above the floor is whatever the difference happens to be — which is why a young Hawaiian volcano on 90 Myr crust comes out 7 km tall and an Emperor guyot on the same crust comes out with its top 2 km down. Islands drown at ~16 Myr. Measured on the shipped field at 0 Ma:

| | drawn | what it should be |
|---|---|---|
| Midway (~28 Ma edifice) | **−77 m** | an atoll — it is one |
| Meiji (~85 Ma, Emperor) | **−2,111 m** | a deep guyot |
| Ninetyeast Ridge | **−1,255 to −2,587 m** | a submarine ridge, crest 1.5–2.5 km |
| Carnegie / Nazca / Cocos ridges | −458 / −768 / −36 m | shallow aseismic ridges |
| Iceland · Réunion · Azores · Cape Verde · Samoa · Society · Marquesas · St Helena | **emergent** | volcanic islands |
| two open-abyss controls | unchanged | unchanged |

Measured over 300 open-abyss points on the rendered globe afterwards: R/B **0.42**, G/B **0.52**, saturation **0.574**. The colour ramp was not touched and has not moved. **The spectral-band and grain-coherence rows of the table above were NOT re-measured** — their reference framing is a set of Google Earth screenshots at a fixed zoom and sun angle, which is not reproducible from a scripted render, so quoting a number against them would be false precision. The direct evidence that the abyss is untouched is that the chains occupy 2% of ocean cells and the open-abyss controls read identically before and after.

Three things follow from the catalogue rather than needing new machinery. **Guyots and atolls** are the same line at different ages. **Ten named aseismic ridges** are entered from their surveyed present-day trace and carried back on their own plate — necessary because several were written on a plate the plume no longer touches (India has taken the Ninetyeast Ridge 5,000 km from Kerguelen, and every plate within 8° of the plume now shares Antarctica's rotation). And the **anti-breach cap** — which existed to stop procedural noise painting turquoise flecks across the abyss — now splits on *do we know its name*: a named volcano's summit comes from its own age, everything procedural stays 1.3 km down. New land is **0.012% of the globe**, and it is Hawaii, the Azores, Bouvet, the Marquesas, Juan Fernández and the Cook–Australs.

**Where the catalogue stops, the model carries on and says so.** The oldest dated trail is ~135 Ma; Earth plainly had plumes at 300 Ma and we do not know where, so the hashed population survives as the top-up beyond the catalogue's reach.

**Not fixed, and known.**

- **Deep-time sea floor cannot be made accurate**, only structurally correct. That crust was subducted; there is no record. The isochron model correlates 0.41 with the surveyed grid where both exist, which is why the surveyed grid is preferred wherever it survives.
- **The axial valley and nodal basins still key off the ridge network**, not age — deliberately, because they describe where the ridge is *now*.
- **Marginal basins are still generic.** The aseismic ridges are now catalogued, but the Philippine Sea and the western Pacific's scatter of back-arc basins are not modelled by slab roll-back; the mechanism is on the Sea of Japan card and not in the geometry.
- **A plume's mirror trail is over-drawn at the short end.** Where a plume sits on a spreading axis it feeds both flanks — Tristan writes Walvis on the African plate and the Rio Grande Rise on the South American — and the catalogue does not record which flank each age span belongs to, so the union is applied to both. The Rio Grande Rise therefore runs a little younger than it should.
- **The Emperor limb is short.** PALEOMAP's Pacific rotation carries the chain to (158°E, 37°N) at 80 Ma where the real Meiji seamount is at (165°E, 53°N). That is the published model's own answer, and the ridge itself is drawn from its surveyed trace rather than from the rotation for exactly this reason.
- **The fabric is a synthesised grain, not surveyed hills.** Its aspect, spectrum and coherence are measured against the reference rather than guessed, and it varies with spreading rate, sediment burial, the baked field's own roughness and — since the fracture-zone work below — with the province it sits in. What it still is not is a survey.
- **Coastlines and shelf breaks stay jagged at texel scale.** At 9.8 km the grid matches the source PaleoDEMs exactly, so there is nothing further to extract: Google Earth's near-shore bathymetry is 15 arc-seconds, some twenty times finer. This is a data limit, not a shader one, and it is where the remaining visible difference lives.

---

## 11. Reference material

`Deep Time Maps and Resources/` (not in git — large images) is the standard this work is measured against.

- **`Google Earth Examples/`** — five screenshots that define "done" for the sea floor. The key finding from them: below the shelf break Google Earth's ocean carries almost **no colour variation**; the whole abyss is one blue-violet and every bit of visible detail is hillshade. An earlier round concluded the opposite ("we need more contrast") and was wrong.
- **Esri Ocean Basemap** — https://www.arcgis.com/apps/mapviewer/index.html?webmap=67ab7f7c535c4687b6518e6d2343e8a2 · GEBCO-based, a second reference alongside Google Earth.
- **Process diagrams** (`.webp`) — continental-margin anatomy, subduction, back-arc basins, slab pull, atoll formation, the supercontinent cycle, the oceanic crust age pattern. The margin diagram is why the canyons are dendritic.
- **~76 deep-time paleogeographic maps** with Ma dates (Scotese / DeepTimeMaps). **Not yet audited against our reconstruction** — the user has asked for a full audit of these as separate work.

`HANDOFF.md` carries the live state, the measured facts, and the work queue for continuing the sea-floor loop in a fresh session.
