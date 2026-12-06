#!/usr/bin/env python3
"""Builds data/handwriting.bin, the templates Shared/Handwriting.swift matches against,
from KanjiVG's stroke paths (https://github.com/KanjiVG/kanjivg, CC BY-SA 3.0).

    python3 -I tools/make_handwriting.py <kanjivg/kanji folder> [--test N]

Each stroke's path is followed along its curves, resampled to POINTS points and the
character scaled into 0-255 (tools/handwriting.py). Kana come first, then kanji by
how common they are (data/kanji.tsv), as the recognizer prefers earlier ones on ties.

Format: "ZHW1", u32 count, u8 points per stroke, then per character:
u32 code point, u8 strokes, strokes × points × (x, y) bytes.
--test N checks recognition on N distorted copies of common characters.
"""
import math
import os
import random
import re
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from handwriting import POINTS, normalize, recognize, resample  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NUMBER = re.compile(r"-?\d*\.?\d+(?:e-?\d+)?")
COMMAND = re.compile(r"([MmCcSsLlHhVvZz])([^MmCcSsLlHhVvZz]*)")


def bezier(p0, p1, p2, p3, steps=8):
    out = []
    for i in range(1, steps + 1):
        t = i / steps
        u = 1 - t
        out.append((u ** 3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t ** 3 * p3[0],
                    u ** 3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t ** 3 * p3[1]))
    return out


def path_points(d):
    """The points along an SVG path (the commands KanjiVG uses)."""
    points, x, y, last_control = [], 0.0, 0.0, None
    for command, args in COMMAND.findall(d):
        values = [float(v) for v in NUMBER.findall(args)]
        relative = command.islower()
        kind = command.upper()
        if kind == "M":
            for i in range(0, len(values), 2):
                x, y = (x + values[i], y + values[i + 1]) if relative else (values[i], values[i + 1])
                points.append((x, y))
            last_control = None
        elif kind == "L":
            for i in range(0, len(values), 2):
                x, y = (x + values[i], y + values[i + 1]) if relative else (values[i], values[i + 1])
                points.append((x, y))
            last_control = None
        elif kind in "HV":
            for v in values:
                if kind == "H":
                    x = x + v if relative else v
                else:
                    y = y + v if relative else v
                points.append((x, y))
            last_control = None
        elif kind == "C":
            for i in range(0, len(values) - 5, 6):
                c = values[i:i + 6]
                if relative:
                    c = [c[0] + x, c[1] + y, c[2] + x, c[3] + y, c[4] + x, c[5] + y]
                points += bezier((x, y), (c[0], c[1]), (c[2], c[3]), (c[4], c[5]))
                last_control = (c[2], c[3])
                x, y = c[4], c[5]
        elif kind == "S":
            for i in range(0, len(values) - 3, 4):
                c = values[i:i + 4]
                if relative:
                    c = [c[0] + x, c[1] + y, c[2] + x, c[3] + y]
                first = (2 * x - last_control[0], 2 * y - last_control[1]) if last_control else (x, y)
                points += bezier((x, y), first, (c[0], c[1]), (c[2], c[3]))
                last_control = (c[0], c[1])
                x, y = c[2], c[3]
    return points


def load(folder):
    characters = {}
    for name in os.listdir(folder):
        match = re.fullmatch(r"([0-9a-f]{5})\.svg", name)
        if not match:
            continue
        code = int(match.group(1), 16)
        text = open(os.path.join(folder, name), encoding="utf-8").read()
        strokes = [path_points(d) for d in re.findall(r'<path[^>]*\sd="([^"]+)"', text)]
        strokes = [s for s in strokes if s]
        if strokes and len(strokes) < 256:
            characters[chr(code)] = strokes
    return characters


def order(characters):
    frequency, levels = {}, {}
    path = os.path.join(ROOT, "data", "kanji.tsv")
    if os.path.exists(path):
        for line in open(path):
            parts = line.rstrip("\n").split("\t")
            if parts[4]:
                frequency[parts[0]] = int(parts[4])
            if parts[3]:
                levels[parts[0]] = int(parts[3])

    def key(c):
        code = ord(c)
        if 0x3041 <= code <= 0x309F:
            return (0, code)
        if 0x30A0 <= code <= 0x30FF:
            return (1, code)
        if c in frequency:
            return (2, frequency[c])
        if c in levels:
            return (3, -levels[c], code)
        return (4, code)
    return sorted(characters, key=key)


def main():
    folder = sys.argv[1]
    characters = load(folder)
    ordered = order(characters)
    templates = []
    with open(os.path.join(ROOT, "data", "handwriting.bin"), "wb") as out:
        out.write(b"ZHW1" + struct.pack("<IB", len(ordered), POINTS))
        for c in ordered:
            strokes = normalize([resample(s) for s in characters[c]])
            quantized = [[(min(255, max(0, round(x))), min(255, max(0, round(y)))) for x, y in s] for s in strokes]
            out.write(struct.pack("<IB", ord(c), len(quantized)))
            for stroke in quantized:
                out.write(bytes(v for point in stroke for v in point))
            templates.append((c, quantized))
    print(f"{len(ordered)} characters, {os.path.getsize(os.path.join(ROOT, 'data', 'handwriting.bin'))} bytes")
    if "--test" in sys.argv:
        count = int(sys.argv[sys.argv.index("--test") + 1])
        rng = random.Random(7)
        common = ordered[:2500]
        top1 = top5 = 0
        for c in rng.sample(common, count):
            drawn = distort(characters[c], rng)
            result = recognize(drawn, templates)
            top1 += result[:1] == [c]
            top5 += c in result[:5]
        print(f"top1 {top1}/{count}  top5 {top5}/{count}")


def distort(strokes, rng):
    """A hand-drawn copy: scaled, sheared, wobbly, sometimes two strokes swapped."""
    sx, sy = rng.uniform(0.7, 1.3), rng.uniform(0.7, 1.3)
    shear, angle = rng.uniform(-0.15, 0.15), rng.uniform(-0.1, 0.1)
    c, s = math.cos(angle), math.sin(angle)
    out = []
    for stroke in strokes:
        pts = []
        for x, y in stroke:
            x, y = x * sx + y * shear, y * sy
            x, y = x * c - y * s, x * s + y * c
            pts.append((x + rng.gauss(0, 2.2), y + rng.gauss(0, 2.2)))
        out.append(pts)
    if len(out) > 3 and rng.random() < 0.3:
        i = rng.randrange(len(out) - 1)
        out[i], out[i + 1] = out[i + 1], out[i]
    return out


if __name__ == "__main__":
    main()
