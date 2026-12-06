#!/usr/bin/env python3
"""Measures the kana-to-kanji search (tools/engine.py, the same as the keyboard's)
on Mozc's quality regression tests and, optionally, on held-out corpus sentences.

    python3 -I tools/test_conversion.py Generated/Nihongo.sqlite [--heldout data/heldout.tsv] [--show]

Mozc's tests (vendor/mozc/src/data/test/quality_regression_test/oss.tsv and
regression.tsv, dictionary_oss/evaluation.tsv) say what the first conversion
of a reading must or must not contain, or which word must be among the first N
candidates. --heldout takes "reading<TAB>sentence" lines and counts exact matches.
"""
import os
import re
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import Engine  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOZC = os.path.join(ROOT, "vendor", "mozc", "src", "data")


def regression_cases():
    files = [os.path.join(MOZC, "test", "quality_regression_test", f) for f in ("oss.tsv", "regression.tsv")]
    for path in files:
        for line in open(path):
            if line.startswith("#") or not line.strip():
                continue
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 4:
                yield parts[1], parts[2], parts[3]
    for line in open(os.path.join(MOZC, "dictionary_oss", "evaluation.tsv")):
        if line.startswith("#"):
            continue
        parts = line.rstrip("\n").split("\t")
        if len(parts) >= 5:
            yield parts[1], parts[4] if parts[3].startswith("Conversion Match") or parts[3].startswith("Conversion Not") else parts[2], parts[3]


def check(engine, reading, value, command):
    candidates = engine.convert(reading)
    top = candidates[0][0] if candidates else ""
    if command == "Conversion Match":
        return re.fullmatch(value, top) is not None, top
    if command == "Conversion Not Match":
        return re.fullmatch(value, top) is None, top
    if command.startswith("Conversion Expected"):
        parts = command.split()
        n = int(parts[2]) if len(parts) > 2 else 1
        texts = [c[0] for c in candidates if c[1] == len(reading)]
        return value in texts[:n], top
    return None, top


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    engine = Engine(args[0])
    show = "--show" in sys.argv
    if "--pair-weight" in sys.argv:
        engine.pair_weight = int(sys.argv[sys.argv.index("--pair-weight") + 1])
    passed = total = 0
    start = time.time()
    seen = set()
    for reading, value, command in regression_cases():
        if (reading, value, command) in seen or not re.fullmatch(r"[ぁ-ゖー]+", reading):
            continue
        seen.add((reading, value, command))
        ok, top = check(engine, reading, value, command)
        if ok is None:
            continue
        total += 1
        passed += ok
        if show and not ok:
            print(f"  ✗ {reading} → {top}   ({command}: {value})")
    elapsed = time.time() - start
    print(f"Mozc regression: {passed}/{total} ({100 * passed / max(total, 1):.1f}%), {1000 * elapsed / max(total, 1):.0f} ms each")
    if "--heldout" in sys.argv:
        path = sys.argv[sys.argv.index("--heldout") + 1]
        exact = chars = right = count = 0
        for line in open(path):
            reading, sentence = line.rstrip("\n").split("\t")
            got = engine.convert(reading)
            top = got[0][0] if got else ""
            count += 1
            exact += top == sentence
            chars += len(sentence)
            right += sum(a == b for a, b in zip(top, sentence)) if len(top) == len(sentence) else 0
            if show and top != sentence and count <= 60:
                print(f"  ✗ {sentence} → {top}")
        print(f"Held out: {exact}/{count} sentences exact ({100 * exact / max(count, 1):.1f}%), "
              f"{100 * right / max(chars, 1):.1f}% characters")


if __name__ == "__main__":
    main()
