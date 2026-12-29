"""Where a piece of today's crust was, and what crust a past point is (3.24).

    ../venv/bin/python crust_frame.py --selftest

The site ships the plate model it draws with: `_p` says which plate owns each
cell of every keyframe and `platerot.json` carries that plate's rotation, so
present-day position = R(age, plate) applied to the cell. That is enough to go
both ways without PALEOMAP's own files or pyGPlates:

    home(age, lon, lat)      the present-day coordinate of the crust there
    track(lon, lat, age_max) where a present-day point was, every 5 Myr

which makes two things possible that were not before. A label can be CHECKED:
the crust it is drawn over at any age has a present-day address, and "Navajo
Erg" had better answer Utah. And the labels can be rebuilt on a machine with
no data/ (paleo_tracks falls back to this). Against the 230 labels tracked with
pyGPlates the two agree to 0.04 degrees in the median.

WHERE THE MODEL HAS NO ANSWER. The raster keeps the 48 largest plates of each
keyframe and gives smaller ones to a neighbour, and crust that has since been
overridden is on no cell. Such a point is carried with the nearest crust that
does have an answer (within REACH degrees of it today).
"""
import functools
import json
import math
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
WEB = os.path.join(HERE, "..", "web")
REACH = 6.0


def key_name(age):
    age = int(age)
    return ("pre_%04d" % age if age > 540 else
            "phan_%04d" % age if age >= 0 else "fut_%04d" % -age)


def unit(lon, lat):
    lo, la = np.radians(lon), np.radians(lat)
    return np.stack([np.cos(la) * np.cos(lo), np.cos(la) * np.sin(lo), np.sin(la)], -1)


def lonlat(v):
    return (float(np.degrees(np.arctan2(v[1], v[0]))),
            float(np.degrees(np.arcsin(np.clip(v[2], -1.0, 1.0)))))


def arc(a, b):
    """Degrees between two (lon, lat) points."""
    return math.degrees(math.acos(max(-1.0, min(1.0, float(unit(*a) @ unit(*b))))))


@functools.lru_cache(None)
def _rot():
    return json.load(open(os.path.join(WEB, "platerot.json")))["rot"]


@functools.lru_cache(None)
def _mats(age):
    """Every slot's rotation as a matrix, past -> present."""
    out = []
    for x, y, z, a in _rot()[str(int(age))]:
        c, s, t = math.cos(a), math.sin(a), 1 - math.cos(a)
        out.append([[t * x * x + c, t * x * y - s * z, t * x * z + s * y],
                    [t * x * y + s * z, t * y * y + c, t * y * z - s * x],
                    [t * x * z - s * y, t * y * z + s * x, t * z * z + c]])
    return np.array(out)


@functools.lru_cache(maxsize=300)
def _slots(age):
    im = Image.open(os.path.join(WEB, "fields", key_name(age) + "_p.webp"))
    return np.asarray(im.convert("RGB"))[..., 0]


def slot_at(age, lon, lat):
    p = _slots(age)
    h, w = p.shape
    return int(p[min(h - 1, max(0, int((90.0 - lat) / 180.0 * h))),
                 int((lon + 180.0) / 360.0 * w) % w])


def home(age, lon, lat):
    """Present-day (lon, lat) of the crust at a point of a past keyframe."""
    return lonlat(_mats(age)[slot_at(age, lon, lat)] @ unit(lon, lat))


def _then(age, lon, lat, prev=None):
    """Past position of a present-day point, or None if no cell carries it."""
    P = unit(lon, lat)
    hits = []
    for k, M in enumerate(_mats(age)):
        q = lonlat(M.T @ P)
        if slot_at(age, *q) == k:
            hits.append(q)
    if not hits:
        return None
    if prev is None or len(hits) == 1:
        return hits[0]
    return min(hits, key=lambda q: arc(q, prev))


def track(lon, lat, age_max, step=5):
    """[[age, lon, lat], ...] from 0 to age_max, the shape paleo_tracks returns."""
    ages = list(range(0, int(age_max) + 1, step))
    ring = [(lon, lat)]
    for r in (1.0, 2.0, 3.0, 4.5, REACH):
        for b in range(0, 360, 45):
            la = lat + r * math.sin(math.radians(b))
            if abs(la) < 89:
                ring.append((lon + r * math.cos(math.radians(b)) /
                             max(0.15, math.cos(math.radians(lat))), la))
    out, prev = [], (lon, lat)
    for a in ages:
        q = (lon, lat) if a == 0 else None
        if q is None:
            for p in ring:
                k = _then(a, p[0], p[1], prev)
                if k is None:
                    continue
                # the neighbour's plate carries the point itself, not the neighbour
                M = _mats(a)[slot_at(a, *k)]
                c = lonlat(M.T @ unit(lon, lat))
                if arc(c, prev) <= 14.0:
                    q = c
                    break
        if q is None:
            continue
        prev = q
        out.append([a, round(((q[0] + 180.0) % 360.0) - 180.0, 1), round(q[1], 1)])
    return out


@functools.lru_cache(None)
def _reference():
    """Tracks pyGPlates made for the catalogued label points (label_tracks_ref.json).
    The small terranes among them ride plates the shipped raster has no slot for."""
    p = os.path.join(HERE, "label_tracks_ref.json")
    return json.load(open(p)) if os.path.exists(p) else {}


class Reconstructor:
    """The part of paleo_tracks.Reconstructor that placing labels uses."""

    def track(self, lon, lat, age_max, step=5):
        ref = _reference().get("%.2f,%.2f" % (lon, lat))
        if ref and step == 5 and ref[-1][0] >= min(540, age_max) - 5:
            return [list(t) for t in ref if t[0] <= age_max + 1e-6], 0
        return track(float(lon), float(lat), min(540, age_max), step), 0


    def named(self, name, lon, lat):
        """The pyGPlates track of a whole feature -- an ocean, a drowned plateau, a
        continent carried as the mean of its fragments -- or None. Such a track
        cannot be redone from one point, and the fragments of several (Shatsky,
        Argoland, Cimmeria) ride plates the raster has no slot for."""
        t = _reference().get("@%s|%.2f,%.2f" % (name, lon, lat))
        return [list(q) for q in t] if t else None


def _selftest():
    L = json.load(open(os.path.join(WEB, "labels.json")))
    d = []
    for l in L:
        tr = l.get("tr")
        if not tr or l["t"] in ("sea", "ocean", "continent") or tr[0][0] != 0:
            continue
        mine = {t[0]: (t[1], t[2]) for t in track(l["lon"], l["lat"], min(540, tr[-1][0]))}
        for a, lo, la in tr:
            if a and a in mine:
                d.append((arc((lo, la), mine[a]), l["n"], a))
    x = np.array([q[0] for q in d])
    print("%d label-ages: median %.2f deg, 90%% within %.2f, 97%% within %.2f"
          % (len(x), np.median(x), np.percentile(x, 90), np.percentile(x, 97)))
    worst = {}
    for q in d:
        worst[q[1]] = max(worst.get(q[1], 0), q[0])
    print("worst:", ", ".join("%s %.0f" % (n, v) for n, v in
                              sorted(worst.items(), key=lambda t: -t[1])[:25]))


if __name__ == "__main__":
    _selftest()
