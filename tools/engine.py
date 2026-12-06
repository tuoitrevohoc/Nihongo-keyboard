"""The kana-to-kanji search, as Shared/NihongoDictionary.swift runs it. The tuning
constants and the steps are the same; tools/test_conversion.py measures them.

A reading is split into dictionary words (the `dict` table: Mozc's open dictionary).
A path's cost is the sum of each word's own cost, the connection cost between it and
the word before (Mozc's part-of-speech matrix, connection.bin), a bonus when the
corpus often has the two words together (data/bigrams.tsv), and what the person
picked before (LearnedWords). The cheapest path over the whole reading is the
sentence offered first.
"""
import math
import os
import sqlite3
import struct

# Tuning, shared with NihongoDictionary.Search.
LONGEST = 16          # kana in one word
BEAM = 16             # best paths kept per position
WORDS = 40            # words tried per reading
NBEST = 5             # whole-reading conversions offered after the best
UNKNOWN_COST = 9000   # a kana no word covers, standing alone
PAIR_WEIGHT = 150     # cost units per ln(1 + times the corpus has the pair)
PAIR_LIMIT = 1500     # the most a pair can take off
LEARN_BASE = 3000     # what one pick takes off: enough to put it first next time
LEARN_WEIGHT = 700    # and per ln(times picked) after that
END = "</s>"


class Engine:
    def __init__(self, db_path, connection_path=None):
        self.db = sqlite3.connect(f"file:{db_path}?immutable=1", uri=True)
        connection_path = connection_path or os.path.join(os.path.dirname(db_path), "connection.bin")
        with open(connection_path, "rb") as f:
            data = f.read()
        assert data[:4] == b"NHC1"
        self.size = struct.unpack("<H", data[4:6])[0]
        self.matrix = data[6:]
        self.step = int(self.meta("connectionStep") or 60)
        self.unknown_id = self.pos_id("名詞,一般,*,*,*,*,*")
        self.exact_cache = {}
        self.pair_cache = {}
        self.learned = {}  # prev -> {word: n}
        self.has_bigrams = self.db.execute(
            "SELECT 1 FROM sqlite_master WHERE name = 'bigram'").fetchone() is not None
        self.pair_weight = PAIR_WEIGHT

    def meta(self, key):
        row = self.db.execute("SELECT value FROM meta WHERE key = ?", (key,)).fetchone()
        return row[0] if row else None

    def pos_id(self, name):
        row = self.db.execute("SELECT id FROM pos WHERE name = ?", (name,)).fetchone()
        return row[0] if row else 0

    def connection(self, right, left):
        return self.matrix[right * self.size + left] * self.step

    def exact(self, reading):
        hit = self.exact_cache.get(reading)
        if hit is None:
            hit = self.db.execute("SELECT cost, word, lid, rid FROM dict WHERE reading = ? ORDER BY cost LIMIT ?",
                                  (reading, WORDS)).fetchall()
            self.exact_cache[reading] = hit
        return hit

    def followers(self, prev):
        hit = self.pair_cache.get(prev)
        if hit is None:
            hit = {}
            if self.has_bigrams and prev:
                for word, n in self.db.execute("SELECT word, n FROM bigram WHERE prev = ?", (prev,)):
                    hit[word] = n
            self.pair_cache[prev] = hit
        return hit

    def pair_bonus(self, prev, word):
        bonus = 0
        n = self.followers(prev).get(word, 0) if prev else 0
        if n:
            bonus += min(PAIR_LIMIT, int(self.pair_weight * math.log(1 + n)))
        picks = self.learned.get(prev, {}).get(word, 0)
        if picks:
            bonus += LEARN_BASE + int(LEARN_WEIGHT * math.log(picks))
        return bonus

    def step_cost(self, path, word):
        cost, text, lid, rid = word
        return (path[0] + self.connection(path[3], lid) + cost - self.pair_bonus(path[2], text))

    def column(self, reading, end, lattice):
        """Best paths over reading[:end]. A path: (cost, text, last word, right id, words)."""
        found = {}
        for start in range(end - 1, max(-1, end - LONGEST - 1), -1):
            paths = lattice[start]
            if not paths:
                continue
            segment = reading[start:end]
            words = self.exact(segment)
            if not words and end - start == 1:
                words = [(UNKNOWN_COST, segment, self.unknown_id, self.unknown_id)]
            for word in words:
                for path in paths:
                    total = self.step_cost(path, word)
                    state = (path[1] + word[1], word[1], word[3])
                    old = found.get(state)
                    if old is None or total < old[0]:
                        found[state] = (total, path[1] + word[1], word[1], word[3], path[4] + (word[1],))
        ranked = sorted(found.values(), key=lambda p: (p[0], p[1]))
        return ranked[:BEAM]

    def lattice(self, reading):
        lattice = [[(0, "", "", 0, ())]]
        for end in range(1, len(reading) + 1):
            lattice.append(self.column(reading, end, lattice))
        return lattice

    def ending(self, path):
        cost = path[0] + self.connection(path[3], 0)
        if self.has_bigrams and path[2]:
            n = self.followers(path[2]).get(END, 0)
            if n:
                cost -= min(PAIR_LIMIT, int(self.pair_weight * math.log(1 + n)))
        return cost

    def convert(self, reading, limit=40):
        """Candidates: (text, kana consumed, words), the likeliest sentence first."""
        if not reading:
            return []
        lattice = self.lattice(reading)
        n = len(reading)
        finals = sorted(lattice[n], key=lambda p: (self.ending(p), p[1]))
        result, seen = [], set()

        def add(text, consumed, words):
            if text not in seen and len(result) < limit:
                seen.add(text)
                result.append((text, consumed, words))

        if finals:
            best = finals[0]
            add(best[1], n, best[4])
            for path in finals[1:NBEST + 1]:
                add(path[1], n, path[4])
        else:
            best = None
        add(reading, n, (reading,))
        add(to_katakana(reading), n, (to_katakana(reading),))
        # Words over the start of the reading: those starting the best sentence
        # (longest first), then the rest by cost.
        pool = []
        for end in range(min(n, LONGEST), 0, -1):
            for cost, word, _, _ in self.exact(reading[:end])[:12]:
                starts = best is not None and best[4] and best[4][0] == word
                pool.append((0 if starts else 1, -end if starts else cost - 300 * end, word, end))
        pool.sort()
        for _, _, word, end in pool:
            add(word, end, (word,))
        return result


def to_katakana(text):
    return "".join(chr(ord(c) + 0x60) if 0x3041 <= ord(c) <= 0x3096 else c for c in text)


class SurfaceSegmenter:
    """Splits written Japanese into Mozc's words, as MeCab would: the cheapest path
    through the dictionary by surface. For tools only (the keyboard reads by kana)."""

    def __init__(self, mozc_dir, engine):
        import glob
        self.engine = engine
        self.words = {}
        for path in glob.glob(os.path.join(mozc_dir, "dictionary0*.txt")):
            with open(path) as source:
                for line in source:
                    reading, lid, rid, cost, word = line.rstrip("\n").split("\t")[:5]
                    if len(word) > 12:
                        continue
                    self.words.setdefault(word, []).append((int(cost), reading, int(lid), int(rid)))
        for word in self.words:
            self.words[word].sort()
            del self.words[word][6:]

    def split(self, text):
        """[(surface, reading)] or None when a character has no word."""
        n = len(text)
        best = [None] * (n + 1)
        best[0] = {0: (0, None, None)}  # rid -> (cost, back pointer)
        for end in range(1, n + 1):
            states = {}
            for start in range(max(0, end - 12), end):
                if not best[start]:
                    continue
                surface = text[start:end]
                options = self.words.get(surface)
                if not options:
                    if end - start == 1:
                        options = [(UNKNOWN_COST, surface, self.engine.unknown_id, self.engine.unknown_id)]
                    else:
                        continue
                for cost, reading, lid, rid in options:
                    for prev_rid, (prev_cost, _, _) in best[start].items():
                        total = prev_cost + self.engine.connection(prev_rid, lid) + cost
                        if rid not in states or total < states[rid][0]:
                            states[rid] = (total, (start, prev_rid), (surface, reading))
            best[end] = states
        if not best[n]:
            return None
        rid = min(best[n], key=lambda r: best[n][r][0] + self.engine.connection(r, 0))
        out, end = [], n
        while end > 0:
            _, (start, prev_rid), token = best[end][rid]
            out.append(token)
            end, rid = start, prev_rid
        return out[::-1]


SLIP_MARGIN = 1500  # a one-key slip must make the sentence this much likelier
KEY_ROWS = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
KEY_PLACE = {c: (r, i) for r, row in enumerate(KEY_ROWS) for i, c in enumerate(row)}


def neighbours(a, b):
    if a == b or a not in KEY_PLACE or b not in KEY_PLACE:
        return False
    (r1, c1), (r2, c2) = KEY_PLACE[a], KEY_PLACE[b]
    return abs(r1 - r2) <= 1 and abs(c1 - c2) <= 1


def best_path(engine, reading):
    lattice = engine.lattice(reading)
    finals = lattice[len(reading)]
    return min(finals, key=lambda p: (engine.ending(p), p[1])) if finals else None


def slip(engine, raw):
    """As NihongoDictionary.slip(letters:): (typed piece, meant piece, corrected sentence) or None."""
    import re as _re
    import romaji
    pieces, pending = romaji.segments(raw)
    if pending or not 3 <= len(pieces) <= 24:
        return None
    reading = "".join(k for _, k in pieces)
    if not _re.fullmatch(r"[ぁ-ゖー]+", reading):
        return None
    typed = best_path(engine, reading)
    best = None
    for index, (piece, _) in enumerate(pieces):
        if len(piece) > 4:
            continue
        for position, letter in enumerate(piece):
            for other in "abcdefghijklmnopqrstuvwxyz":
                if not neighbours(letter, other):
                    continue
                changed = piece[:position] + other + piece[position + 1:]
                fixed = [p for p, _ in pieces]
                fixed[index] = changed
                kana, rest = romaji.kana_part("".join(fixed))
                if rest or kana == reading or not _re.fullmatch(r"[ぁ-ゖー]+", kana):
                    continue
                path = best_path(engine, kana)
                if not path:
                    continue
                score = engine.ending(path) + SLIP_MARGIN
                if score < engine.ending(typed) and (best is None or score < best[0]):
                    best = (score, piece, changed, path[1])
    return best[1:] if best else None
