#!/usr/bin/env python3
"""Counts word pairs in the corpus for ranking conversions and predicting the next word.

    python3 -I tools/make_bigrams.py Generated/Nihongo.sqlite [--holdout]

Reads data/corpus.txt (the Tanaka Corpus sentences, tools/prepare-data.py), splits each
stretch between punctuation into Mozc's words (engine.SurfaceSegmenter, so the words are
those the keyboard's search walks through) and writes data/bigrams.tsv: "prev, word, n",
with "</s>" as the word after the last of a stretch. Pairs seen once are dropped: counts
only, never text. --holdout keeps every fifth stretch out and writes them, with their
readings, to data/heldout.tsv for tools/test_conversion.py --heldout.
"""
import collections
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import Engine, SurfaceSegmenter  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOZC = os.path.join(ROOT, "vendor", "mozc", "src", "data", "dictionary_oss")
STOPS = re.compile(r"[。、！？!?「」『』（）()…・,.\s]+")
JAPANESE = re.compile(r"[ぁ-ゖァ-ヺー一-鿿々〆]+")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    engine = Engine(args[0])
    holdout = "--holdout" in sys.argv
    limit = int(sys.argv[sys.argv.index("--limit") + 1]) if "--limit" in sys.argv else None
    segmenter = SurfaceSegmenter(MOZC, engine)
    pairs = collections.Counter()
    heldout = []
    stretches = 0
    with open(os.path.join(ROOT, "data", "corpus.txt")) as corpus:
        for number, line in enumerate(corpus):
            if limit and number >= limit:
                break
            for stretch in STOPS.split(line.strip()):
                if not stretch or not JAPANESE.fullmatch(stretch) or len(stretch) > 40:
                    continue
                stretches += 1
                tokens = segmenter.split(stretch)
                if not tokens:
                    continue
                if holdout and stretches % 5 == 0:
                    reading = "".join(r for _, r in tokens)
                    if 4 <= len(stretch) and re.fullmatch(r"[ぁ-ゖー]+", reading):
                        heldout.append((reading, stretch))
                    continue
                words = [w for w, _ in tokens]
                for prev, word in zip(words, words[1:] + ["</s>"]):
                    pairs[(prev, word)] += 1
    with open(os.path.join(ROOT, "data", "bigrams.tsv"), "w") as out:
        for (prev, word), n in sorted(pairs.items()):
            if n >= 2:
                out.write(f"{prev}\t{word}\t{n}\n")
    if holdout:
        with open(os.path.join(ROOT, "data", "heldout.tsv"), "w") as out:
            for reading, stretch in heldout[:3000]:
                out.write(f"{reading}\t{stretch}\n")
    print(f"{stretches} stretches, {sum(1 for n in pairs.values() if n >= 2)} pairs kept"
          + (f", {len(heldout)} held out" if holdout else ""))


if __name__ == "__main__":
    main()
