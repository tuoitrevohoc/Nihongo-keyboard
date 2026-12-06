"""Reference implementation of the handwriting matcher in Shared/Handwriting.swift.

Kept in Python so the data preparation and the accuracy test share one
definition of resampling and normalisation with the app.
"""
import math

POINTS = 5          # points per stroke after resampling
SKIP = 70.0         # cost of a stroke present on one side only (0-255 space)


def resample(stroke, n=POINTS):
    """n points evenly spaced along the stroke's length."""
    if len(stroke) == 1:
        return [stroke[0]] * n
    lengths = [0.0]
    for (x0, y0), (x1, y1) in zip(stroke, stroke[1:]):
        lengths.append(lengths[-1] + math.hypot(x1 - x0, y1 - y0))
    total = lengths[-1]
    if total == 0:
        return [stroke[0]] * n
    out, j = [], 0
    for k in range(n):
        target = total * k / (n - 1)
        while j < len(stroke) - 2 and lengths[j + 1] < target:
            j += 1
        span = lengths[j + 1] - lengths[j]
        t = 0 if span == 0 else (target - lengths[j]) / span
        t = min(max(t, 0), 1)
        (x0, y0), (x1, y1) = stroke[j], stroke[j + 1]
        out.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
    return out


def normalize(strokes):
    """Fit the character's bounding box into 0-255, keeping its aspect ratio, centred."""
    xs = [x for s in strokes for x, _ in s]
    ys = [y for s in strokes for _, y in s]
    w, h = max(xs) - min(xs), max(ys) - min(ys)
    # A single dot or line must not be blown up to fill the box.
    size = max(w, h, 1e-6)
    scale = 255.0 / size
    ox = (255.0 - w * scale) / 2 - min(xs) * scale
    oy = (255.0 - h * scale) / 2 - min(ys) * scale
    return [[(x * scale + ox, y * scale + oy) for x, y in s] for s in strokes]


def stroke_cost(a, b):
    return sum(math.hypot(ax - bx, ay - by) for (ax, ay), (bx, by) in zip(a, b)) / len(a)


def score(drawn, template):
    """Lower is better. Strokes are aligned in order; unmatched ones cost SKIP."""
    n, m = len(drawn), len(template)
    inf = float("inf")
    prev = [j * SKIP for j in range(m + 1)]
    for i in range(1, n + 1):
        cur = [i * SKIP] + [inf] * m
        for j in range(1, m + 1):
            cur[j] = min(prev[j - 1] + stroke_cost(drawn[i - 1], template[j - 1]),
                         prev[j] + SKIP, cur[j - 1] + SKIP)
        prev = cur
    return prev[m] / max(n, m)


def recognize(drawn, templates, limit=10):
    """drawn: raw strokes (lists of points). templates: [(char, strokes)]."""
    strokes = normalize([resample(s) for s in drawn])
    n = len(strokes)
    results = []
    for char, template in templates:
        if abs(len(template) - n) > 3:
            continue
        results.append((score(strokes, template), char))
    results.sort()
    return [c for _, c in results[:limit]]
