"""Where the rivers run: centrelines with a width, in the alpha of `_d` (3.29).

    python3 river_field.py [--ages 0,100] [--part k/n] [--show DIR]

The drainage channel of `_d` is a 20 km raster of log flow. Drawn directly it
gave threads one screen pixel wide at best, dropped the Indus and half of the
Nile and the Ganges at 0 Ma, and knew nothing of how wide a river is. This
stores the rivers as LINES.

ROUTING. The keyframe's own ground, filled from the sea inward; on ground that
is level to the 8-bit field the filling front moves at a speed set by a noise,
so a river crosses a plain on a winding course (a uniform front gives ruled
diagonals). Runoff is rain less what the air takes back (Budyko's curve on the
era's temperature), and an arid reach loses some of its water to the ground.
What arrives at the sea is a discharge in km3 a year; today's world total comes
out near the observed 37-40 thousand.

THE LINES. Cells above 12 km3 a year, traced from sources to mouths, smoothed.
Four sizes: 12, 110, 420 and 1600 km3 a year (the Seine, the Rhine and Danube, the
Mississippi, the Congo). Where one of the larger three meets the sea on low
ground it splits into a delta of three to five arms.

TODAY IS SURVEYED: Natural Earth's 10 m river centrelines (public domain),
rivers of scale rank 0 to 8, in present_rivers.json.

THE CODE. One byte per texel: 63*size + distance to the nearest line, 0..62 at
0.45 km a step; 255 is "none within 27 km". Distance is unsigned; the shader
finds which side of the line each corner of a cell lies on, so a line between
texel centres is recovered to a few hundred metres. Lossless (the alpha plane
of a lossy WebP is), 40-90 KB a keyframe. The other three channels are copied
as they are, from the RGB file's own decoded values.

Run after build_surface.py; rederive_fields.py calls it.
"""
import heapq
import json
import os
import sys

import numpy as np
from numba import njit
from PIL import Image

import crust_frame as CF
from climate import climate_at

HERE = os.path.dirname(os.path.abspath(__file__))
FIELDS = os.path.join(HERE, "..", "web", "fields")
W, H = 2048, 1024
R = 6371.0
STEP_KM, FAR = 0.45, 62
CELL = 19.55                                    # km, a cell's height
SIZES = (12.0, 110.0, 420.0, 1600.0)            # km3 a year
DY = 180.0 / H * np.pi / 180 * R                # km
LAT = 90.0 - (np.arange(H) + .5) / H * 180.0
LON = (np.arange(W) + .5) / W * 360.0 - 180.0


def _g(a, s):
    from scipy.ndimage import gaussian_filter
    return gaussian_filter(a, s, mode=("nearest", "wrap"))


@njit(cache=True)
def _flood(z, sea, slow, eps):
    """Priority flood from the sea. Level ground is crossed in the order of a
    travel time (slow: seconds per cell), so the paths over it wind."""
    H, W = z.shape
    out = z.copy()
    rec = np.full(H * W, -1, np.int64)
    order = np.empty(H * W, np.int64)
    n = 0
    heap = [(0.0, 0.0, 0)]
    heap.pop()
    for y in range(H):
        for x in range(W):
            if sea[y, x]:
                shore = False
                for dy in (-1, 0, 1):
                    for dx in (-1, 0, 1):
                        ny = y + dy
                        if 0 <= ny < H and not sea[ny, (x + dx) % W]:
                            shore = True
                if shore:
                    heapq.heappush(heap, (0.0, 0.0, y * W + x))
    done = np.zeros((H, W), np.bool_)
    best = np.full((H, W), 1e18)
    tb = np.full((H, W), 1e18)
    while heap:
        e, t, i = heapq.heappop(heap)
        y, x = i // W, i % W
        if done[y, x]:
            continue
        done[y, x] = True
        if not sea[y, x]:
            order[n] = i
            n += 1
        cl = max(np.cos((90 - (y + .5) / H * 180) * np.pi / 180), .08)
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                ny, nx = y + dy, (x + dx) % W
                if (dy == 0 and dx == 0) or ny < 0 or ny >= H or done[ny, nx] or sea[ny, nx]:
                    continue
                L = np.sqrt((dx * cl) ** 2 + dy * dy)
                zz = max(z[ny, nx], e)
                # a cell that is below the front is reached through it: level ground
                tt = t + L * slow[ny, nx] if zz <= e + 1e-6 else 0.0
                # steepest way down among the neighbours that are done
                if zz < best[ny, nx] - 1e-6 or (zz <= best[ny, nx] + 1e-6 and tt < tb[ny, nx]):
                    best[ny, nx] = zz
                    tb[ny, nx] = tt
                    rec[ny * W + nx] = i
                    heapq.heappush(heap, (zz, tt, ny * W + nx))
    return rec, order[:n], best


@njit(cache=True)
def _steepest(best, rec, sea, z):
    """On a slope the receiver is the steepest of the eight."""
    H, W = z.shape
    for y in range(H):
        cl = max(np.cos((90 - (y + .5) / H * 180) * np.pi / 180), .08)
        for x in range(W):
            if sea[y, x]:
                continue
            g, k = 0.02, -1
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    ny, nx = y + dy, (x + dx) % W
                    if (dy == 0 and dx == 0) or ny < 0 or ny >= H:
                        continue
                    b = 0.0 if sea[ny, nx] else best[ny, nx]
                    s = (best[y, x] - b) / np.sqrt((dx * cl) ** 2 + dy * dy)
                    if s > g:
                        g, k = s, ny * W + nx
            if k >= 0:
                rec[y * W + x] = k
    return rec


@njit(cache=True)
def _accumulate(rec, order, run, loss, keep):
    q = run.copy()
    for a in range(order.size - 1, -1, -1):
        i = order[a]
        q[i] = max(q[i] * keep[i] - loss[i], 0.0)
        j = rec[i]
        if j >= 0:
            q[j] += q[i]
    return q


def ground(age):
    e = np.asarray(Image.open(os.path.join(FIELDS, CF.key_name(age) + "_e.avif")).convert("L").resize((W, H), Image.BOX), float)
    s = 2 * e / 255.0 - 1
    return np.sign(s) * s * s * 8000.0


def discharge(age, z):
    import precambrian as PRE
    r = np.asarray(Image.open(os.path.join(FIELDS, CF.key_name(age) + "_r.webp")).convert("L").resize((W, H), Image.BILINEAR), float) / 255.0 * 1.3
    sea = z < 0
    s2 = np.sin(np.radians(LAT))[:, None] ** 2
    T = (26.0 - 24.0 * s2 - 26.0 * s2 ** 3) + (climate_at(age)["temp"] + .55) * (4.0 + 15.0 * s2) - np.clip(z, 0, None) * .0058
    P = 2900.0 * np.clip(r, 0, None) ** 0.8                    # mm a year; tuned on today: 37,000 km3 a year in all, the Amazon 5000, the Congo 1800, the Mississippi 420
    PET = 1500.0 * np.clip((T + 8.0) / 34.0, 0.06, 1.3)
    x = PET / np.maximum(P, 1.0)
    ET = P * np.sqrt(x * np.tanh(1 / x) * (1 - np.exp(-x)))   # Budyko
    area = DY * DY * np.cos(np.radians(LAT))[:, None] * np.ones((1, W))
    run = np.where(sea, 0, np.maximum(P - ET, 0) * 1e-6 * area)
    dry = np.clip((PET - P) / 900.0, 0, 1)
    P3 = CF.unit(*np.meshgrid(LON, LAT))
    n = PRE.fbm3(np.moveaxis(P3, -1, 0).reshape(3, -1) * (R / 260.0), 77, octaves=3).reshape(H, W)
    slow = np.exp(9.0 * (n - .5))
    zz = np.where(sea, 0.0, np.maximum(z, 0.5) + 6.0 * (n - .5))
    rec, order, best = _flood(zz, sea, slow, 0.0)
    rec = _steepest(best, rec, sea, zz)
    # the receiver changed on slopes: order by filled height, then by the flood's own order
    rank = np.empty(H * W, np.int64)
    rank[order] = np.arange(order.size)
    order = order[np.argsort(best.ravel()[order], kind="stable")]
    q = _accumulate(rec, order, run.ravel(), (0.10 * dry).ravel(), (1 - .0035 * dry).ravel())
    return q.reshape(H, W), rec, sea, T


def _size(q):
    return int(np.searchsorted(SIZES, q)) - 1


def trace(q, rec, sea):
    """Lines as (lon/lat array, size), from each source to where it joins a
    larger one or the sea."""
    Q = q.ravel()
    on = (Q >= SIZES[0]) & ~sea.ravel()
    idx = np.flatnonzero(on)
    up = np.full(H * W, -1, np.int64)                    # the main stem above each cell
    order = idx[np.argsort(Q[idx])]
    for i in order:                                      # the largest writes last
        j = rec[i]
        if j >= 0 and on[j]:
            up[j] = i
    lines, mouths = [], []
    for i in idx:
        j = rec[i]
        if j >= 0 and on[j] and up[j] == i:
            continue                                     # carried on by the stem below
        path = [j] if j >= 0 else []
        k = i
        while k >= 0:
            path.append(k)
            k = up[k]
        if len(path) < 5:
            continue
        path = np.array(path)
        p = CF.unit(LON[path % W], LAT[path // W])
        if j >= 0 and sea.ravel()[j]:
            mouths.append(len(lines))
        lines.append([p, np.where(sea.ravel()[path], Q[i], Q[path])])
    return lines, mouths


def smooth(p, s=1.6):
    from scipy.ndimage import gaussian_filter1d
    if len(p) < 4:
        return p
    a = gaussian_filter1d(p, s, axis=0, mode="nearest")
    w = np.minimum(np.minimum(np.arange(len(p)), np.arange(len(p))[::-1]) / 3.0, 1)[:, None]
    a = a * w + p * (1 - w)                              # the ends stay where they join
    return a / np.linalg.norm(a, axis=1, keepdims=True)


def delta(p, q, z, seed):
    """Arms from an apex some tens of km up the line, to a front turned to sea."""
    sz = _size(q[0])
    if sz < 1:
        return []
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))] * R
    reach = (55, 95, 160)[sz - 1]
    k = int(np.searchsorted(d, reach))
    if k >= len(p) - 1 or k < 2:
        return []
    lon, lat = np.degrees(np.arctan2(p[k][1], p[k][0])), np.degrees(np.arcsin(p[k][2]))
    zz = z[int(np.clip((90 - lat) / 180 * H, 0, H - 1)), int((lon + 180) / 360 * W) % W]
    if zz > 90:
        return []
    a, m = p[k], p[0]
    t = m - a * (m @ a)
    n = np.cross(a, t)
    rng = np.random.default_rng(seed)
    out = []
    for ang in ((-26, 24), (-34, -13, 21), (-40, -20, 14, 33))[sz - 1]:
        th = np.radians(ang + rng.uniform(-5, 5))
        u = np.linspace(0, 1.02, 14)[:, None]
        bow = .10 * np.sin(np.pi * u) * np.sign(ang)
        v = a + u * (t * np.cos(th) + n * np.sin(th)) + bow * n * .6
        out.append((v / np.linalg.norm(v, axis=1, keepdims=True), max(sz - 1, 0)))
    return out


def present():
    """The surveyed lines, evened to a point every 6 km and smoothed over ~12: a
    bend finer than the lattice only confuses the shader's solve, which draws its
    own meanders."""
    from scipy.ndimage import gaussian_filter1d
    d = json.load(open(os.path.join(HERE, "present_rivers.json")))
    out = []
    for s, c in d["lines"]:
        p = CF.unit(np.array(c)[:, 0], np.array(c)[:, 1])
        k = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))] * R
        n = max(int(k[-1] / 6), 1) + 1
        q = np.stack([np.interp(np.linspace(0, k[-1], n), k, p[:, i]) for i in range(3)], 1)
        if n > 4:
            a = gaussian_filter1d(q, 2.0, axis=0, mode="nearest")
            w = np.minimum(np.minimum(np.arange(n), np.arange(n)[::-1]) / 4.0, 1)[:, None]
            q = a * w + q * (1 - w)
        if k[-1] > 0:
            out.append((q / np.linalg.norm(q, axis=1, keepdims=True), s))
    return out


def lines_at(age, stats=None):
    if age == 0:
        p = present()
        return p + offshore(p, ground(0) >= 0)
    z = ground(age)
    q, rec, sea, T = discharge(age, z)
    if stats is not None:
        o = rec.reshape(H, W)
        land = ~sea
        end = land & (o >= 0)
        end[end] = sea.ravel()[o[end]]
        stats["total"] = q[end].sum()
        stats["top"] = np.sort(q[end])[::-1][:8].round().tolist()
    lines, mouths = trace(q, rec, sea)
    out = []
    for i, (p, qq) in enumerate(lines):
        p = smooth(p)
        if i in mouths:
            out += delta(p, qq, z, i + 7)
        s = np.array([_size(v) for v in qq])
        a = 0
        for b in range(1, len(s) + 1):                   # one piece per size
            if b == len(s) or s[b] != s[a]:
                if s[a] >= 0:
                    out.append((p[max(a - 1, 0):b + 1], int(s[a])))
                a = b
    return out + offshore([o for o in out if len(o[0]) > 1], ~sea)


def offshore(lines, land):
    """The larger rivers' lines run on over the sea, one size smaller at a time:
    the shader reads them there as the plume of silt."""
    far = _g(land.astype(np.float32), 9.0)
    gy, gx = np.gradient(far)
    out = []
    for p, s in lines:
        if s < 1 or len(p) < 2:
            continue
        for end, prev in ((p[0], p[1]), (p[-1], p[-2])):
            pos, d = end.copy(), end - prev
            path, wet = [pos], 0
            for k in range(6 * s + 4):
                lat, lon = np.degrees(np.arcsin(np.clip(pos[2], -1, 1))), np.degrees(np.arctan2(pos[1], pos[0]))
                y, x = int(np.clip((90 - lat) / 180 * H, 0, H - 1)), int((lon + 180) / 360 * W) % W
                if land[y, x]:
                    if k > 2 or wet:
                        break
                else:
                    wet += 1
                E = np.array([-np.sin(np.radians(lon)), np.cos(np.radians(lon)), 0])
                N = np.cross(pos, E)
                a = -gx[y, x] / max(np.cos(np.radians(lat)), .1) * E + gy[y, x] * N
                a = a / max(np.linalg.norm(a), 1e-9)
                d = .72 * d / max(np.linalg.norm(d), 1e-9) + .28 * a
                pos = pos + d / max(np.linalg.norm(d), 1e-9) * 14 / R
                pos /= np.linalg.norm(pos)
                path.append(pos)
            if wet < 2:
                continue
            path = np.array(path)
            n = max(len(path) // (s + 1), 1)
            for j in range(s + 1):
                q = path[j * n:(j + 1) * n + 1 if j < s else None]
                if len(q) > 1:
                    out.append((q, s - j))
    return out


@njit(cache=True, fastmath=True)
def _cost(d0, d1, d2, d3, Lx, fx, fy, w, gt):
    """How far the shader's solve of one cell (rivAt) strays from the true lines
    in it: missed line, plus river drawn where there is none."""
    if min(min(d0, d1), min(d2, d3)) > 27.9:
        return 9.0 * w.sum()
    b = 1e18
    B = C = D = 0.0
    for q in range(8):
        b1 = d1 if q % 2 == 0 else -d1
        c1 = d2 if (q // 2) % 2 == 0 else -d2
        e1 = d3 if q < 4 else -d3
        gx = (b1 - d0 + e1 - c1) / (2 * Lx)
        gy = (c1 - d0 + e1 - b1) / (2 * CELL)
        t, h = (d0 + e1 - b1 - c1) / 20.0, gx * gx + gy * gy - 1
        e = t * t + h * h
        if e < b:
            b, B, C, D = e, b1, c1, e1
    s = 0.0
    for k in range(len(fx)):
        o = abs((d0 * (1 - fx[k]) + B * fx[k]) * (1 - fy[k]) + (C * (1 - fx[k]) + D * fx[k]) * fy[k])
        s += w[k] * min(o * o, 9.0)
    for m in range(25):
        if gt[m] > 3.0:
            x, y = .1 + .2 * (m % 5), .1 + .2 * (m // 5)
            o = abs((d0 * (1 - x) + B * x) * (1 - y) + (C * (1 - x) + D * x) * y)
            if o < 2.5:
                s += .9 * min(gt[m] - 3.0, 3.0) * (2.5 - o)
    return s


@njit(cache=True, fastmath=True)
def _around(v, y, x, dist, cy, cx, cid, ptr, FX, FY, WT, GT):
    """The cost of the four cells round a corner, were its distance v."""
    H, W = dist.shape
    old, s = dist[y, x], 0.0
    dist[y, x] = v
    for dy in range(-1, 1):
        for dx in range(-1, 1):
            if 0 <= y + dy < H - 1:
                c = cid[y + dy, (x + dx) % W]
                if c >= 0:
                    yy, xx = cy[c], cx[c]
                    x1 = (xx + 1) % W
                    Lx = CELL * max(np.cos(np.pi / 2 - (yy + 1.0) / H * np.pi), .03)
                    a, b = ptr[c], ptr[c + 1]
                    s += _cost(dist[yy, xx], dist[yy, x1], dist[yy + 1, xx], dist[yy + 1, x1], Lx, FX[a:b], FY[a:b], WT[a:b], GT[c])
    dist[y, x] = old
    return s


@njit(cache=True, fastmath=True)
def _fit(code, act, cy, cx, ptr, FX, FY, WT, GT, cid, cand, sizes, sweeps):
    """Coordinate descent over the corner codes: each takes the distance to
    whichever nearby river, or the plain number, that makes its four cells
    solve closest to the truth."""
    H, W = code.shape
    dist = np.empty((H, W), np.float32)
    for y in range(H):
        for x in range(W):
            v = code[y, x]
            dist[y, x] = 28.5 if v > 251 else (v % 63) * STEP_KM
    for sw in range(sweeps):
        for n in range(len(act)):
            y, x = act[n] // W, act[n] % W
            best = _around(dist[y, x], y, x, dist, cy, cx, cid, ptr, FX, FY, WT, GT)
            if best < .8:
                continue
            bv, bs = dist[y, x], -1
            if sw == 0:
                for g in range(cand.shape[0]):
                    v = cand[g, n]
                    if v < 28.0:
                        v = np.rint(v / STEP_KM) * STEP_KM
                        s = _around(v, y, x, dist, cy, cx, cid, ptr, FX, FY, WT, GT)
                        if s < best - .2:
                            best, bv, bs = s, v, sizes[g]
            else:
                for k in range(sw % 2, 63, 2):
                    s = _around(k * STEP_KM, y, x, dist, cy, cx, cid, ptr, FX, FY, WT, GT)
                    if s < best - .2:
                        best, bv = s, k * STEP_KM
            dist[y, x] = bv
            if bv < 28.2:
                sz = bs if bs >= 0 else (code[y, x] // 63 if code[y, x] < 252 else 0)
                code[y, x] = 63 * sz + int(np.rint(bv / STEP_KM))
    return code


def raster(lines, fit=True):
    from scipy.spatial import cKDTree
    P, S, I = [], [], []
    for i, (p, s) in enumerate(lines):
        L = np.linalg.norm(np.diff(p, axis=0), axis=1) * R
        for a, b, l in zip(p[:-1], p[1:], L):
            n = max(int(np.ceil(l / 1.5)), 1)
            t = (np.arange(n) / n)[:, None]
            P.append(a * (1 - t) + b * t)
            S.append(np.full(n, s))
            I.append(np.full(n, i % 6))
    code = np.full((H, W), 255, np.uint8)
    if not P:
        return code
    P, S, I = np.concatenate(P), np.concatenate(S), np.concatenate(I)
    P /= np.linalg.norm(P, axis=1, keepdims=True)
    X = CF.unit(*np.meshgrid(LON, LAT)).reshape(-1, 3)
    reach = (FAR + 1) * STEP_KM
    near, _ = cKDTree(P).query(X, distance_upper_bound=reach / R, workers=2)
    act = np.flatnonzero(np.isfinite(near))
    Xa = X[act]
    cand, sizes = [], []
    for s in range(4):
        for g in range(6):
            m = (S == s) & (I == g)
            if m.any():
                d, _ = cKDTree(P[m]).query(Xa, distance_upper_bound=reach / R, workers=2)
                cand.append(np.where(np.isfinite(d), d * R, 99))
                sizes.append(s)
    cand, sizes = np.array(cand, np.float32), np.array(sizes)
    j = np.argmin(cand - 2.0 * sizes[:, None], axis=0)   # a big river's bank counts before a brook's
    b = cand[j, np.arange(len(act))]
    code.ravel()[act] = 63 * sizes[j] + np.minimum(np.rint(b / STEP_KM), FAR)
    if not fit:
        return code
    # the true lines, cell by cell
    lon, lat = np.degrees(np.arctan2(P[:, 1], P[:, 0])), np.degrees(np.arcsin(np.clip(P[:, 2], -1, 1)))
    x, y = (lon + 180) / 360 * W - .5, np.clip((90 - lat) / 180 * H - .5, 0, H - 1.001)
    kx, ky = np.floor(x).astype(int), np.floor(y).astype(int)
    key = ky * W + kx % W
    o = np.argsort(key, kind="stable")
    ay, ax = act // W, act % W
    cells = np.unique(np.concatenate([np.clip(ay + dy, 0, H - 2) * W + (ax + dx) % W for dy in (-1, 0) for dx in (-1, 0)]))
    ptr = np.r_[np.searchsorted(key[o], cells), len(o)]
    ptr[-1] = np.searchsorted(key[o], cells[-1], side="right")
    cy, cx = cells // W, cells % W
    gx, gy = np.meshgrid(.1 + .2 * np.arange(5), .1 + .2 * np.arange(5))
    glon = (cx[:, None] + gx.ravel() + .5) / W * 360 - 180
    glat = 90 - (cy[:, None] + gy.ravel() + .5) / H * 180
    gt, _ = cKDTree(P).query(CF.unit(glon.ravel(), glat.ravel()), distance_upper_bound=12 / R, workers=2)
    gt = np.minimum(np.where(np.isfinite(gt), gt * R, 12), 12).reshape(-1, 25).astype(np.float32)
    cid = np.full((H, W), -1, np.int64)
    cid[cy, cx] = np.arange(len(cells))
    wt = (np.array([.7, 1., 1.4, 2.])[S] / 1.0)[o]
    return _fit(code, act, cy, cx, ptr, (x - kx)[o], (y - ky)[o], wt, gt, cid, cand, sizes, 5)


def bake(age, show=None):
    st = {}
    L = lines_at(age, st)
    code = raster(L)
    f = os.path.join(FIELDS, CF.key_name(age) + "_d.webp")
    if show:
        os.makedirs(show, exist_ok=True)
        np.save(os.path.join(show, "riv_%d.npy" % age), code)
    else:
        rgb = np.asarray(Image.open(f).convert("RGB"))
        Image.fromarray(np.dstack([rgb, code])).save(f, "WEBP", quality=88, method=6, exact=True)
    print("%5d Ma  %5d lines, sizes %s  %s  %d KB" % (age, len(L), np.bincount([s for _, s in L], minlength=4).tolist(),
          "to the sea %d km3/yr, largest %s" % (st["total"], st["top"]) if st else "", os.path.getsize(f) // 1024), flush=True)


def main():
    odd = [a for a in sys.argv[1:] if a.startswith("--") and a not in ("--ages", "--part", "--show")]
    if odd:
        sys.exit("unknown %s; write --ages A,B with a space" % odd[0])    # read as no --ages, it would do every one
    arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
    man = [int(m["age"]) for m in json.load(open(os.path.join(FIELDS, "manifest.json")))]
    ages = [int(a) for a in arg("--ages", ",".join(map(str, man))).split(",")]
    k, n = [int(x) for x in arg("--part", "0/1").split("/")]
    for a in ages[k::n]:
        bake(a, arg("--show", None))


if __name__ == "__main__":
    main()
