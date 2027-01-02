"""Where the rivers run: centrelines with a width, in the alpha of `_d` (3.29).

    python3 river_field.py [--ages 0,100] [--part k/n] [--show DIR]
    python3 river_field.py --fields notes/fields --reaches new --out new/fields --ages 0,5,50,55,100,300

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
ground, look for a broad plain and room on the coast for up to seven
channels. Trace the main stem unchanged and fit the forks to both the
terrain and the space left by the other lines.

TODAY IS SURVEYED: Natural Earth's 10 m river centrelines (public domain),
rivers of scale rank 0 to 8, in present_rivers.json. Complete exposed
coastal ends first and count existing outlets before adding any forks.

THE CODE. One byte per texel: 63*size + distance to the nearest line, 0..62 at
0.45 km a step; 255 is "none within 27 km". Distance is unsigned; the shader
finds which side of the line each corner of a cell lies on, so a line between
texel centres is recovered to a few hundred metres. Lossless (the alpha plane
of a lossy WebP is), 40-90 KB a keyframe. The other three channels are copied
as they are, from the RGB file's own decoded values.

(3.57) Leave that field intact for drainage. Store complete outlet paths
in a separate RIFF chunk in the same WebP. --reaches replays saved paths
without the routing inputs. --show exports the checked paths and alpha.
"""
import heapq
import json
import os

import numpy as np
from numba import njit
from PIL import Image

# Saved reaches need only the shipped images (3.57).
try:
    import crust_frame as CF
except ModuleNotFoundError as error:
    if error.name != "crust_frame":
        raise
    CF = None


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


def ground(age, detail=False):
    image = Image.open(os.path.join(FIELDS, CF.key_name(age) + "_e.avif")).convert("L")
    e = np.asarray(image.resize((W, H), Image.BOX), float)
    s = 2 * e / 255.0 - 1
    z = np.sign(s) * s * s * 8000.0
    return (z, np.asarray(image)) if detail else z


def discharge(age, z):
    from climate import climate_at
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


def _grid(p):
    """Continuous grid coordinates. Cell (y, x) has centre (x+.5, y+.5)."""
    return np.stack(((np.arctan2(p[..., 1], p[..., 0]) / (2*np.pi) + .5) * W,
                     (.5 - np.arcsin(np.clip(p[..., 2], -1, 1)) / np.pi) * H), -1)


def _unit(xy):
    return CF.unit(xy[..., 0] * (360 / W) - 180, 90 - xy[..., 1] * (180 / H))


def _length(v):
    return np.hypot(v[..., 0], v[..., 1])


def _cross(a, b):
    return a[..., 0]*b[..., 1] - a[..., 1]*b[..., 0]


def _local(xy, origin, scale):
    v = xy - origin
    v[..., 0] -= W * np.rint(v[..., 0] / W)
    return v * scale


class _Channels:
    """Index the surveyed or routed segments by row. Work in units of DY
    locally, so east-west spacing still means kilometres at high latitude."""
    def __init__(self, lines, z, fine=None):
        self.z, self.fine = z, fine
        self.sizes = np.array([s for p, s in lines])
        self.xy = [_grid(p) for p, s in lines]
        a = np.concatenate([p[:-1] for p in self.xy])
        b = np.concatenate([p[1:] for p in self.xy])
        ix = np.argsort(a[:, 1], kind="stable")
        self.a, self.b = a[ix], b[ix]
        self.id = np.repeat(np.arange(len(lines)), [len(p)-1 for p in self.xy])[ix]
        self.added = []
        self.outlets = []
        self.finished = []

    def nearby(self, origin, scale, radius):
        lo, hi = np.searchsorted(self.a[:, 1], [origin[1]-radius-2, origin[1]+radius+2])
        a = _local(self.a[lo:hi], origin, scale)
        keep = abs(a[:, 0]) < radius+2
        a, b = a[keep], _local(self.b[lo:hi][keep], origin, scale)
        ids = self.id[lo:hi][keep]
        for path in self.added:
            if abs(path[0, 1]-origin[1]) < radius+16:
                v = _local(path, origin, scale)
                if abs(v[0, 0]) < radius+16:
                    a, b = np.vstack((a, v[:-1])), np.vstack((b, v[1:]))
        return a, b, ids

    def height(self, xy):
        return self.z[np.clip(np.floor(xy[..., 1]).astype(int), 0, H-1),
                      np.floor(xy[..., 0]).astype(int) % W]


def _clear(path, a, b):
    """Segment intersection in the local chart. Only the take-off may touch."""
    u = path[:-1, None]
    v = path[1:, None] - u
    w = b - a
    den = _cross(v, w)
    t, s = _cross(a-u, w), _cross(a-u, v)
    return not np.any((t*den > 1e-9) & (abs(t) <= abs(den)) &
                      (s*den >= 0) & (abs(s) <= abs(den)))


def _coast(net, origin, scale, radius):
    """Wet cells with a dry neighbour. Return also the surrounding plain."""
    rx = int(np.ceil(radius / scale[0])) + 1
    ry = radius + 1
    y, x = np.mgrid[-ry:ry+1, -rx:rx+1]
    grid = np.stack((x, y), -1) + np.floor(origin) + .5
    v = (grid-origin)*scale
    h = net.height(grid)
    land = h >= 0
    edge = ~land & (np.roll(land, 1, 0) | np.roll(land, -1, 0) |
                    np.roll(land, 1, 1) | np.roll(land, -1, 1))
    d = _length(v)
    return v[edge & (d <= radius)], h[d <= 5.5]


def _courses(net, origin, scale, start, tangent, targets, branch):
    """Fit whole courses, not just endpoints. Vary the bow and the phase of
    a smaller meander. The end constraints keep the join tangent and the
    outlet fixed. Compare height, rises, length and turn over each course."""
    chord = targets - start
    length = _length(chord)
    direction = chord / length[:, None]
    cosine = direction @ tangent
    keep = (cosine > (.34 if branch else .05))
    if branch:
        keep &= (length >= 3.2) & (length <= 14) & (cosine < .985)
    if not keep.any():
        return []
    direction, length, cosine = direction[keep], length[keep], cosine[keep]
    side = np.stack((-direction[:, 1], direction[:, 0]), 1)
    t = np.linspace(0, 1, 41)[None, :, None]
    initial = np.broadcast_to(tangent, direction.shape)
    if branch:
        normal = np.array([-tangent[1], tangent[0]])
        initial = .94*tangent + .342*np.sign(direction @ normal)[:, None]*normal
    # A stable phase tied to the fork, independent of line enumeration.
    phase = (origin[0]*.73 + origin[1]*1.67 + start[0] - start[1]) % (2*np.pi)
    bend = np.sin(np.pi*t)**2
    arc = t*direction[:, None] + t*(1-t)**2*(initial-direction)[:, None]
    wave = bend * np.sin(2*np.pi*t + phase) * (.041 if branch else .025)
    paths = start + length[None, :, None, None] * (
        arc + side[:, None] * (wave + np.array([0., -.071, .071])[:, None, None, None]*bend))
    paths = paths.reshape(-1, len(t[0]), 2)
    h = net.height(origin + paths/scale)
    wet = h < 0
    # Stop at first shore. Never hop an island or shortcut across a bay.
    good = wet[:, -1] & ~wet[:, 0] & ~np.any(wet[:, :-1] & ~wet[:, 1:], axis=1)
    length = np.tile(length, 3)
    cosine = np.tile(cosine, 3)
    good &= wet.sum(axis=1)*length/40 < 1.45
    h = np.maximum(h, 0)
    rise = np.maximum(0, np.diff(h, axis=1)).sum(axis=1)
    if branch:
        good &= (h.max(axis=1) < 95) & (rise < 65)
    else:
        good &= h.max(axis=1) < np.maximum(2*h[:, 0]+100, 135)
    score = length + (4 if branch else 9)*(1-cosine) + h.mean(axis=1)/18 + rise/20
    if branch:
        score += 1.1*abs(length-7) - length
    else:
        # A narrow inlet or a levee can vanish in the BOX reduction.
        # Penalize climbing out of a wet hollow at source resolution.
        rows, cols = net.fine.shape
        x, y = np.moveaxis((origin + paths/scale)*[cols/W, rows/H], -1, 0)
        raw = net.fine[np.clip(y.astype(int), 0, rows-1), x.astype(int) % cols]
        fine = np.maximum(0., raw/127.5 - 1)**2*8000
        escape = np.sum(np.maximum(np.diff(fine, axis=1), 0), axis=1)
        inland = np.maximum.accumulate(raw[:, ::-1] >= 128, axis=1)[:, ::-1]
        score += .15*(fine.mean(axis=1)/50 + escape/35 + np.sum((raw < 128) & inland, axis=1))
    return [(score[j], paths[j]) for j in np.flatnonzero(good)]


def _landing(net, origin, scale, path):
    """Check every cell crossed, including thin slivers near corners and
    the compressed columns in the polar regions."""
    wet = net.height(_crossings(origin + path/scale)) < 0
    return not np.any(wet[:-1] & ~wet[1:])


def _crossings(xy):
    a, v = xy[:-1], np.diff(xy, axis=0)
    # Partition each segment at the grid lines in either direction.
    stops = [np.arange(len(xy))]
    for u, du in zip(a.T, v.T):
        jump = np.floor(u+du) - np.floor(u)
        j = np.repeat(np.arange(len(u)), abs(jump).astype(int))
        if len(j):
            k = np.arange(len(j))-np.searchsorted(j, j)
            edge = np.floor(u[j]) + np.where(du[j] > 0, k+1, -k)
            stops.append(j + (edge-u[j])/du[j])
    t = np.sort(np.concatenate(stops))
    t = .5*(t[1:]+t[:-1])
    j = np.minimum(t.astype(int), len(v)-1)
    return a[j]+(t-j)[:, None]*v[j]


def _scale(e):
    return np.array([max(.03, np.hypot(e[0], e[1])), 1.])


def _join(net, origin, scale, tangent, s, path, a, b):
    """Two survey tips competing for the same outlet. If the lower
    reaches run together, flow into the larger one before the shore."""
    for xy, size in net.finished:
        if size < s or abs(xy[-1, 1]-origin[1]) > 11:
            continue
        v = _local(xy, origin, scale)
        if _length(v[-1]-path[-1]) >= 1.9:
            continue
        d = _length(v)
        ok = (d > .45) & (d < _length(path[-1])*.93)
        ok &= np.sum(v*tangent, axis=1) > .53*d
        ok &= net.height(xy) >= 0
        for j in np.flatnonzero(ok[:-1]):
            end = v[j+1]-v[j]
            end /= max(_length(end), 1.e-9)
            if end @ v[j] < .40*d[j]:
                continue
            t = np.linspace(0., 1., 15)[:, None]
            arm = t*t*(3-2*t)*v[j] + t*(1-t)*d[j]*((1-t)*tangent - t*end)
            test = arm.copy()
            test[-1] += 1e-5*(test[-2]-test[-1])
            if _clear(test, a, b) and np.all(net.height(origin + arm/scale) >= 0):
                return arm


def _finish(net, i, p, s):
    """Survey order is not flow order. Ignore joins, sources and inland
    termini. Continue an exposed low end in the direction it arrived."""
    origin = _grid(p[0])
    scale = _scale(p[0])
    h = net.height(origin)
    if h > 400:
        return
    targets, _ = _coast(net, origin, scale, 8)
    if not len(targets):
        return
    a, b, ids = net.nearby(origin, scale, 9)
    other = ids != i
    ends = np.vstack((a[:len(ids)][other], b[:len(ids)][other]))
    if np.any(_length(ends) < .19):
        return
    if h < 0:
        return p
    v = -_local(_grid(p[:min(6, len(p))]), origin, scale)
    if _length(v[-1]) < .25:
        return
    trend = v[-1]/_length(v[-1])
    tangent = v[1]/max(_length(v[1]), 1e-9)
    distance = _length(targets)
    # A gap shorter than one survey sample between successive reaches
    # is a join, not an invitation to run a second channel beside the first.
    ends = ends[np.tile(net.sizes[ids[other]] >= s, 2)]
    if np.any((_length(ends) < .34) & (np.sum(ends*trend, axis=1) > .65*_length(ends))):
        return
    # In a braid a dangling survey end well inland can be closer
    # to another stem than to any water. Do not invent a parallel river.
    if distance.min() > 5 and np.any(_length(ends) < 1.5):
        return
    larger = net.sizes[ids] > s
    if len(p) < 10 and np.any(_length(np.vstack((a[:len(ids)][larger], b[:len(ids)][larger]))) < 2):
        return
    if distance.min() > 2 and s >= 2 and np.any(_length(ends) < 1.0):
        return
    if distance.min() > (2.5 if h > 200 else 7.8):
        return
    # Uphill headwaters can lie nearer a different coast than their mouth.
    keep = (targets @ trend > .15*distance) & (distance <= distance.min()+2.5)
    if not keep.any() or (h > 150 and distance.min() > 4):
        return
    routes = _courses(net, origin, scale, np.zeros(2), tangent, targets[keep], False)
    if not routes:
        return
    tips = _local(np.array(net.outlets), origin, scale) if net.outlets else None

    def cost(item):
        score, path = item
        if tips is not None:
            score += 6*max(0, 2.65-_length(tips-path[-1]).min())
        # Prefer a clear corridor after the first cell as well as a clear tip.
        gap = _length(path[15::8, None]-a).min(axis=1)
        score += 2*np.maximum(0, 1.45-gap).sum()
        return score

    for _, path in sorted(routes, key=cost):
        if _clear(path, a, b) and _landing(net, origin, scale, path):
            join = _join(net, origin, scale, tangent, s, path, a, b)
            xy = origin + (path if join is None else join)/scale
            if join is None:
                net.finished.append((xy, s))
            net.added.append(xy)
            return np.vstack((_unit(xy[1:])[::-1], p))


def delta(net, p, size):
    """One main stem, mouth first, with staggered forks across a coastal
    plain. Reserve room both on the trunk and along the receiving shore."""
    origin, scale = _grid(p[0]), _scale(p[0])
    targets, plain = _coast(net, origin, scale, (0, 6, 8, 11)[size])
    land = plain[plain >= 0]
    if not .23 < np.mean(plain < 0) < .70 or len(land) == 0:
        return []
    if np.mean(land < 55) < (.63 if size == 1 else .33) or np.mean(land < 95) < .65:
        return []
    stem = _local(_grid(p), origin, scale)
    d = np.r_[0, np.cumsum(_length(np.diff(stem, axis=0)))]
    # A drowned valley has banks on both sides of the line at the mouth.
    k = min(np.searchsorted(d, 3.), len(d)-1)
    if d[k] < 2 or _length(stem[k]) < 1:
        return []
    down = -stem[k]/_length(stem[k])
    across = np.array([-down[1], down[0]])
    probes = np.arange(1, 6)[:, None, None]*down + np.arange(-5, 6)[:, None]*across
    water = net.height(origin + probes/scale) < 0
    # A bay can look open straight ahead but still have two confining banks.
    if water[:4, 3:8].mean() < .50 or max(water[:, :3].mean(), water[:, -3:].mean()) < .50:
        return []
    if np.any(net.height(_grid(p[(d > 1.5) & (d < 6)])) < 0):
        return []
    tips = _local(np.array(net.outlets), origin, scale)
    targets = targets[_length(targets) >= 2.6]
    for tip in tips[_length(tips) < 14]:
        targets = targets[_length(targets-tip) >= 2.6]
    if not len(targets):
        return []
    a, b, _ = net.nearby(origin, scale, 16)
    routes = []
    last = 0
    for j in np.flatnonzero((d >= 2.7) & (d <= (0, 7.5, 10, 13)[size])):
        if d[j]-last < .65 or not 0 <= net.height(_grid(p[j])) < 90:
            continue
        last = d[j]
        v = stem[j-1]-stem[j]
        if _length(v) < .01:
            continue
        for score, path in _courses(net, origin, scale, stem[j], v/_length(v), targets, True):
            routes.append((score, j, path))
    # Prefer channels which open out promptly. One cell can solve only
    # one crossing of each edge. Keep a clear strip after the fork.
    ranked = []
    for score, j, path in routes:
        gap = _length(path[10::5, None]-a).min(axis=1)
        if np.any(gap < np.linspace(.38, 1.95, len(gap))):
            continue
        score += 2*np.maximum(0, np.linspace(1, 2.7, len(gap))-gap).sum()
        ranked.append((score, j, path))
    ranked.sort(key=lambda item: item[0])

    def compatible(j, path, k, q):
        if abs(d[j]-d[k]) < 1.25 or _length(path[-1]-q[-1]) < 2.6:
            return False
        if not _clear(path, q[:-1], q[1:]):
            return False
        pair = _length(path[:, None]-q)
        gap = np.minimum(pair.min(axis=1), pair.min(axis=0))[12::4]
        return np.all(gap >= np.linspace(1.0, 2.35, len(gap)))

    taken, alternatives = [], []
    for _, j, path in ranked:
        if any(not compatible(j, path, k, q) for k, q in taken):
            if len(taken) == 1:
                alternatives.append((j, path))
            continue
        if not _clear(path, a, b) or not _landing(net, origin, scale, path):
            continue
        taken.append((j, path))
        if len(taken) >= (0, 2, 4, 6)[size]:
            break
    # The cheapest course may occupy the middle of the only open
    # frontage. Try a pair on either side of it before conceding space.
    if len(taken) == 1:
        valid = []
        for j, path in alternatives[:48]:
            if not _clear(path, a, b) or not _landing(net, origin, scale, path):
                continue
            pair = next(((k, q) for k, q in valid if compatible(j, path, k, q)), None)
            if pair is not None:
                taken = [pair, (j, path)]
                break
            valid.append((j, path))
    out = []
    for j, path in taken:
        arm = _unit(origin + path/scale)
        arm[0] = p[j]
        out.append((arm, max(0, size-1-(len(out) >= 3))))
    for _, path in taken:
        net.added.append(origin + path/scale)
        net.outlets.append(origin + path[-1]/scale)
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


class _Lines(list):
    # raster's six candidate groups depend on line order. Retain the old
    # slot numbers even at mouths where a fan has been removed.
    def __init__(self):
        super().__init__()
        self.groups = []
        self.paths = []
        self.path_sizes = []


def _slots(p, qq, z):
    sz = _size(qq[0])
    if sz < 1:
        return 0
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))] * R
    k = np.searchsorted(d, (55, 95, 160)[sz-1])
    if k < 2 or k >= len(p)-1:
        return 0
    x, y = _grid(p[k]).astype(int)
    return sz+1 if z[min(y,H-1), x%W] <= 90 else 0


def _surveyed(z, fine, stats):
    lines = present()
    if not lines:
        return _Lines()
    # An enclosed sea may be stored at zero with its depth in the lake
    # plane, not as negative elevation. Do not change general drainage.
    w = os.path.join(FIELDS, CF.key_name(0) + "_w.webp")
    if os.path.exists(w):
        water = Image.open(w)
        depth = water.getchannel("R") if "R" in water.getbands() else water.convert("L")
        depth = np.asarray(depth.resize((W, H), Image.BOX))
        # sqrt(depth / 2600) * 255, about 7 m at the drawn lake edge.
        z = np.where((depth >= 13) & (z < 2), -1., z)
    net = _Channels(lines, z, fine)
    mouths = []
    edits, ranks = [], []
    for i in sorted(range(len(lines)), key=lambda i: (-lines[i][1], -len(lines[i][0]))):
        p, s = lines[i]
        if s < 1:
            continue
        # Try the lower end first on short, free-standing pieces.
        h0, h1 = net.height(net.xy[i][[0, -1]])
        for reverse in (h1 <= h0, h1 > h0):
            q = _finish(net, i, p[::-1] if reverse else p, s)
            if q is None:
                continue
            if len(q) > len(p):
                ranks.append(s)
                edits.append(q[:len(q)-len(p)+1][::-1])
            if net.height(_grid(q[0])) < 0:
                net.outlets.append(_grid(q[0]))
                mouths.append((i, q, s, len(q)-len(p)))
            elif stats is not None:
                stats.setdefault("joins", []).append(i)
            p = q[::-1] if reverse else q
            lines[i] = (p, s)
            break
    if stats is not None:
        stats["ends"] = [(i, CF.lonlat(p[0]), n) for i,p,s,n in mouths]
    # Nearby surveyed outlets already occupy this frontage. Preserve the
    # actual number and size of their branches.
    extra = []
    for i, p, s, n in mouths:
        # At 6 km per sample, require an independent reach of roughly
        # 120 km (300 km for class 1), not a short surveyed distributary.
        if len(p)-n < (50 if s == 1 else 20):
            continue
        near = _length(_local(np.array(net.outlets), _grid(p[0]), _scale(p[0])))
        if np.count_nonzero(near < 9) > 1:
            continue
        arms = delta(net, p, s)
        if arms and stats is not None:
            stats.setdefault("fans", []).append((i, CF.lonlat(p[0]), len(arms)+1))
        extra.extend(arms)
    out = _Lines()
    out.extend(lines + extra)
    out.paths = edits + [p for p,s in extra]
    out.path_sizes = ranks + [s for p,s in extra]
    out.age = 0
    return out


def lines_at(age, stats=None):
    if CF is None:
        raise ImportError("Routing needs crust_frame. Use --reaches DIR to replay saved paths.")
    if age == 0:
        z, fine = ground(age, detail=True)
        return _surveyed(z, fine, stats)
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
    out = _Lines()
    out.age = age
    stems = []
    offset = 0
    mouths = set(mouths)
    for i, (p, qq) in enumerate(lines):
        p = smooth(p)
        if i in mouths and qq[0] > SIZES[1]:
            stems.append((i, p, qq[0]))
            offset += _slots(p, qq, z)
        s = np.searchsorted(SIZES, qq) - 1
        a = 0
        for b in range(1, len(s) + 1):                   # one piece per size
            if b == len(s) or s[b] != s[a]:
                if s[a] >= 0:
                    out.groups.append(len(out)+offset)
                    out.append((p[max(a - 1, 0):b + 1], int(s[a])))
                a = b
    if not stems:
        return out
    net = _Channels(out, z)
    net.outlets = [_grid(p[0]) for i, p, flow in stems]
    for i, p, flow in sorted(stems, key=lambda m: -m[2]):
        arms = delta(net, p, _size(flow))
        if arms and stats is not None:
            stats.setdefault("fans", []).append((i, CF.lonlat(p[0]), len(arms)+1))
        out.paths.extend(q for q, s in arms)
        out.path_sizes.extend(s for q, s in arms)
        out.extend(arms)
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


def _river_distance(code, y, x, fx, fy):
    """Fit the signs at the sample latitude as in rivAt (3.57)."""
    right = (x+1) % W
    v = np.array([code[y, x], code[y, right], code[y+1, x], code[y+1, right]])
    a, b, c, d = np.where(v > 251, 28.5, v % 63 * STEP_KM)
    L = CELL*np.maximum(.03, np.sin((y+.5+fy)*np.pi/H))
    best = np.full(len(x), np.inf)
    dist = np.full(len(x), 99.)
    for i in range(8):
        B, C, D = (-b if i&1 else b), (-c if i&2 else c), (-d if i&4 else d)
        h = ((B-a+D-C)/(2*L))**2 + ((C-a+D-B)/(2*CELL))**2 - 1
        e = ((a+D-B-C)/20)**2 + h*h
        use = e < best
        fit = (a*(1-fx)+B*fx)*(1-fy) + (C*(1-fx)+D*fx)*fy
        dist[use] = np.abs(fit[use])
        best[use] = e[use]
    return np.where(np.min(v, axis=0) > 251, 99., dist)


def raster(lines, fit=True):
    # (3.57) A mouth pass starts with a finished map. Re-fitting even a
    # single bank can redirect a whole catchment in a parent tile.
    if hasattr(lines, "age"):
        name = os.path.join(FIELDS, CF.key_name(lines.age) + "_d.webp")
        return np.array(Image.open(name).convert("RGBA").getchannel("A"))
    from scipy.spatial import cKDTree
    code = np.full((H, W), 255, np.uint8)
    if not lines:
        return code
    # Same samples as per-segment linspace(endpoint=False), in bulk.
    groups = np.arange(len(lines))
    if hasattr(lines, "groups"):
        groups[:len(lines.groups)] = lines.groups
    counts = np.array([len(p)-1 for p, s in lines])
    A = np.concatenate([p[:-1] for p, s in lines])
    B = np.concatenate([p[1:] for p, s in lines])
    n = np.maximum(1, np.ceil(np.linalg.norm(B-A, axis=1)*R/1.5).astype(int))
    seg = np.repeat(np.arange(len(n)), n)
    t = ((np.arange(len(seg)) - (np.cumsum(n)-n)[seg]) / n[seg])[:, None]
    P = A[seg]*(1-t) + B[seg]*t
    line = np.repeat(np.arange(len(lines)), counts)[seg]
    S = np.array([s for p, s in lines])[line]
    I = groups[line] % 6
    del A, B, seg, line, t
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
    o = o[np.isin(key[o], cells)]
    ptr = np.r_[np.searchsorted(key[o], cells), len(o)]
    cy, cx = cells // W, cells % W
    gx, gy = np.meshgrid(.1 + .2 * np.arange(5), .1 + .2 * np.arange(5))
    glon = (cx[:, None] + gx.ravel() + .5) / W * 360 - 180
    glat = 90 - (cy[:, None] + gy.ravel() + .5) / H * 180
    gt, _ = cKDTree(P).query(CF.unit(glon.ravel(), glat.ravel()), distance_upper_bound=12 / R, workers=2)
    gt = np.minimum(np.where(np.isfinite(gt), gt * R, 12), 12).reshape(-1, 25).astype(np.float32)
    cid = np.full((H, W), -1, np.int64)
    cid[cy, cx] = np.arange(len(cells))
    wt = (np.array([.7, 1., 1.4, 2.])[S] / 1.0)[o]
    args = (code, act, cy, cx, ptr, (x - kx)[o], (y - ky)[o], wt, gt, cid, cand, sizes)
    _fit(*args, 5)
    return code


def _webp_chunks(data):
    assert data[:4] == b'RIFF' and data[8:12] == b'WEBP'
    i = 12
    while i < len(data):
        n = int.from_bytes(data[i+4:i+8], 'little')
        size = 8 + n + n % 2
        yield data[i:i+size]
        i += size


def _on_trunk(code, sea, fork):
    # (3.57) Walk the mapped trough at the first carver's spacing.
    # A small distance at just one corner may be an isolated pool.
    from scipy.ndimage import label
    row, col = np.mgrid[-6:7, -6:7]
    x = fork[0]+col*.25/max(.03, np.sin(fork[1]*np.pi/H))
    y = fork[1]+row*.25
    if y.min() < .5 or y.max() >= H-.5:
        return False
    u, v = (x-.5).ravel(), (y-.5).ravel()
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    d = _river_distance(code, j, i % W, u-i, v-j)
    bed = (d.reshape(x.shape) < .75*DY/4) & ~sea[y.astype(int), x.astype(int) % W]
    ids, _ = label(bed, np.ones((3, 3), int))
    return bed[6, 6] and np.any((ids == ids[6, 6]) & (np.hypot(row, col)*DY/4 >= 15))


def _ocean(wet):
    # (3.57) Exclude lakes below sea level. Join the pieces of the
    # largest body of water across the date line, including diagonals.
    from scipy.ndimage import label
    ids, n = label(wet, np.ones((3, 3), int))
    if not n:
        return wet
    links = {}
    right = np.pad(ids[:, -1], 1)
    for y, a in enumerate(ids[:, 0]):
        for b in right[y:y+3]:
            if a and b:
                links.setdefault(a, set()).add(b)
                links.setdefault(b, set()).add(a)
    ocean = {1+np.bincount(ids.ravel())[1:].argmax()}
    todo = list(ocean)
    while todo:
        more = links.get(todo.pop(), set()) - ocean
        ocean.update(more)
        todo.extend(more)
    return np.isin(ids, list(ocean))


def outlets(paths, code, image):
    # (3.57) Check the actual saved line. A low cell alone need not be
    # open water, and a survey join can end on another arm inland.
    fine = np.asarray(image)
    sea = np.asarray(image.resize((W, H), Image.BOX)) < 128
    ocean = _ocean(sea)
    for size, path in paths:
        p = np.array(path, float)
        if len(p) < 2 or not np.isfinite(p).all() or np.any((p[:, 1] < .5) | (p[:, 1] >= H-.5)):
            continue
        if not _on_trunk(code, sea, np.rint(p[0]*1024)/1024):
            continue
        p[:, 0] -= W*np.rint((p[:, 0]-p[0, 0])/W)
        # (3.57) Most of the finer shore must agree. Aim into the
        # wet part of this cell, away from any remaining dry corner.
        scale = np.array([fine.shape[1]/W, fine.shape[0]/H])
        i, j = np.floor(p[-1]*scale).astype(int)
        shore = fine[j-1:j+1, [(i-1) % fine.shape[1], i % fine.shape[1]]]
        dry = np.argwhere(shore >= 128)
        if len(dry) > 1 or shore.mean() > 126.5:
            continue
        if len(dry):
            p[-1] += (.5-dry[0, ::-1])/scale
        # (3.57) Smaller bends between the surveyed tip and the shore.
        # Pin both ends and test the bent line against the same cells.
        step = DY*np.array([max(.03, np.sin(p[0, 1]*np.pi/H)), 1.])
        v = np.diff(p, axis=0)*step
        d = np.r_[0., np.cumsum(_length(v))]
        if d[-1] < 1:
            continue
        t = np.linspace(0, d[-1], 1+int(np.ceil(d[-1]/1.25)))
        p = np.stack([np.interp(t, d, coord) for coord in p.T], 1)
        d = t
        phase = p[0] @ [17.32, 4.67]
        wave = (1.65*np.sin(.23*d+phase+.7*np.sin(.13*d)) +
                .61*np.sin(.54*d-phase) + .21*np.sin(1.22*d+phase))
        normal = np.gradient(p*step, axis=0)[:, ::-1]*[-1, 1]
        bend = wave*np.clip(np.minimum(d, d[-1]-d)/7, 0, 1)
        offset = normal*(bend/np.maximum(.01, _length(normal)))[:, None]/step
        # Walk every grid crossing in order. Reject the whole line on
        # a return to land, even across a single corner of a cell.
        for weight in (1., .5, 0.):
            line = np.rint((p+weight*offset)*1024)/1024
            x, y = np.floor(np.vstack((line[0], _crossings(line), line[-1]))).astype(int).T
            if y.min() < 0 or y.max() >= H:
                continue
            wet = sea[y, x % W]
            if not wet[0] and ocean[y[-1], x[-1] % W] and not np.any(wet[:-1] & ~wet[1:]):
                break
        else:
            continue
        yield int(size), line.tolist()


def with_outlets(original, arms):
    # (3.57) An ordinary decoder still sees the exact surveyed trunks.
    body = b'WEBP' + b''.join(c for c in _webp_chunks(original) if c[:4] != b'ARMS')
    if arms:
        # A grid origin and signed steps in 1/1024 cell units (19 m).
        data = bytearray()
        for size, path in arms:
            base = np.floor(path[0])
            steps = np.diff(np.vstack((base, path)), axis=0)*1024
            assert np.abs(steps).max() < 32768
            data += np.asarray([size, len(path), *base], '<i2').tobytes()
            data += steps.astype('<i2').tobytes()
        body += b'ARMS' + len(data).to_bytes(4, 'little') + data
    return b'RIFF' + len(body).to_bytes(4, 'little') + body


def bake(age, key, reaches=None, out=None, show=None):
    import time
    start = time.monotonic()
    if reaches:
        with open(os.path.join(reaches, 'reaches_%d.json' % age)) as fp:
            paths = json.load(fp)
    else:
        lines = lines_at(age)
        paths = [(s, _grid(p)) for p, s in zip(lines.paths, lines.path_sizes)]
    name = key + '_d.webp'
    f = os.path.join(FIELDS, name)
    code = np.asarray(Image.open(f).convert('RGBA').getchannel('A'))
    # --show saved the checked, bent lines, including the last shore step (3.57).
    if reaches:
        arms = paths
    else:
        image = Image.open(os.path.join(FIELDS, key + '_e.avif')).convert('L')
        arms = list(outlets(paths, code, image))
    if show:
        os.makedirs(show, exist_ok=True)
        np.save(os.path.join(show, "riv_%d.npy" % age), code)
        with open(os.path.join(show, "reaches_%d.json" % age), "w") as fp:
            json.dump(arms, fp, separators=(",", ":"))
    if out or not show:
        with open(f, 'rb') as fp:
            data = with_outlets(fp.read(), arms)
        os.makedirs(out or FIELDS, exist_ok=True)
        with open(os.path.join(out or FIELDS, name), 'wb') as fp:
            fp.write(data)
    print("%5d Ma  %d/%d outlets  %.2f s" % (age, len(arms), len(paths), time.monotonic()-start), flush=True)


def main():
    import argparse
    global FIELDS
    parser = argparse.ArgumentParser()
    parser.add_argument('--fields', default=FIELDS)
    parser.add_argument('--ages')
    parser.add_argument('--part', default='0/1')
    parser.add_argument('--show')
    parser.add_argument('--reaches', help='directory of finished reaches_AGE.json from --show')
    parser.add_argument('--out')
    args = parser.parse_args()
    FIELDS = args.fields
    with open(os.path.join(FIELDS, "manifest.json")) as fp:
        keys = {int(m["age"]): m["e"].rsplit("_e.", 1)[0] for m in json.load(fp)}
    ages = list(map(int, args.ages.split(','))) if args.ages else list(keys)
    k, n = map(int, args.part.split('/'))
    for a in ages[k::n]:
        bake(a, keys[a], args.reaches, args.out, args.show)


if __name__ == "__main__":
    main()
