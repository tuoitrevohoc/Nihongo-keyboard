#!/usr/bin/env python3
"""Builds Generated/Nihongo.sqlite and Generated/connection.bin.

    python3 -I scripts/build-db.py Generated/Nihongo.sqlite [--if-stale]

Sources:
  vendor/mozc/src/data/dictionary_oss  Mozc's open dictionary (fetched by scripts/bootstrap.sh):
                                       readings, words, part-of-speech ids, costs and the
                                       connection costs between parts of speech
  data/meanings/*.tsv, data/examples.tsv, data/jlpt/words.tsv, data/accents.tsv, data/kanji.tsv
                                       (tools/prepare-data.py)
  data/bigrams.tsv                     word pairs from the corpus (tools/make_bigrams.py), optional

Tables:
  dict(reading, cost, word, lid, rid)  the conversion dictionary, by reading
  entries(word, reading, en, en_short, rank, accent)
  gloss(word, lang, meaning, brief)    meanings in the other languages
  jlpt(word, level, reading), example(word, ja, en)
  kanji(kanji, strokes, grade, jlpt, freq, onyomi, kunyomi, en, fr, es, pt)
  bigram(prev, word, n), follow(head, rest, rank)
  meta(key, value)

connection.bin: "NHC1", u16 size, then size×size bytes: the cost of a word with right id r
followed by one with left id l at [r * size + l], divided by CONNECTION_STEP.
"""
import glob
import os
import sqlite3
import struct
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MOZC = os.path.join(ROOT, "vendor", "mozc", "src", "data", "dictionary_oss")
DATA = os.path.join(ROOT, "data")
CONNECTION_STEP = 60
# Proper nouns past this cost are rare names; dropping them keeps the database small.
PROPER_NOUN_LIMIT = 7000
LONGEST_READING = 24
# Uncommon words' meanings are cut to this many characters.
MEANING_LIMIT = 160


def inputs():
    files = glob.glob(os.path.join(MOZC, "dictionary0*.txt")) + [
        os.path.join(MOZC, "id.def"), os.path.join(MOZC, "connection_single_column.txt")]
    files += glob.glob(os.path.join(DATA, "**", "*.tsv"), recursive=True)
    files.append(os.path.abspath(__file__))
    return files


def is_stale(target):
    if not os.path.exists(target):
        return True
    built = os.path.getmtime(target)
    return any(os.path.exists(f) and os.path.getmtime(f) > built for f in inputs())


def tsv(path):
    if not os.path.exists(path):
        return
    with open(path) as source:
        for line in source:
            yield line.rstrip("\n").split("\t")


def build_dictionary(db):
    ids = [line.split(" ", 1)[1].strip() for line in open(os.path.join(MOZC, "id.def"))]
    # The table is its own index by reading: every conversion query is a range of readings.
    db.execute("CREATE TABLE dict(reading TEXT, cost INTEGER, word TEXT, lid INTEGER, rid INTEGER, "
               "PRIMARY KEY(reading, cost, word, lid, rid)) WITHOUT ROWID")
    rows, seen = [], set()
    for path in sorted(glob.glob(os.path.join(MOZC, "dictionary0*.txt"))):
        for parts in tsv(path):
            reading, lid, rid, cost, word = parts[:5]
            lid, rid, cost = int(lid), int(rid), int(cost)
            if len(reading) > LONGEST_READING:
                continue
            if "固有名詞" in ids[lid] and cost >= PROPER_NOUN_LIMIT:
                continue
            key = (reading, word, lid, rid)
            if key in seen:
                continue
            seen.add(key)
            rows.append((reading, cost, word, lid, rid))
    rows.sort()
    db.executemany("INSERT INTO dict VALUES (?, ?, ?, ?, ?)", rows)
    # Parts of speech the app needs to know by name.
    db.execute("CREATE TABLE pos(id INTEGER PRIMARY KEY, name TEXT)")
    db.executemany("INSERT INTO pos VALUES (?, ?)", list(enumerate(ids)))
    return len(rows)


def build_connection(target):
    path = os.path.join(MOZC, "connection_single_column.txt")
    with open(path) as source:
        size = int(source.readline())
        values = bytearray(size * size)
        for index, line in enumerate(source):
            values[index] = min(255, (int(line) + CONNECTION_STEP // 2) // CONNECTION_STEP)
    with open(target, "wb") as out:
        out.write(b"NHC1" + struct.pack("<H", size) + bytes(values))
    return size


def build_entries(db):
    accents = {}
    for word, reading, accent in tsv(os.path.join(DATA, "accents.tsv")):
        accents.setdefault((word, reading), accent)
    db.execute("CREATE TABLE entries(word TEXT PRIMARY KEY, reading TEXT, en TEXT, en_short TEXT, "
               "rank INTEGER, accent TEXT) WITHOUT ROWID")
    rows, common = [], set()
    for word, readings, meaning, brief, rank in tsv(os.path.join(DATA, "meanings", "en.tsv")):
        first = readings.split(" / ")[0]
        if int(rank) < 99:
            common.add(word)
        elif len(meaning) > MEANING_LIMIT:
            meaning = meaning[:MEANING_LIMIT].rsplit(";", 1)[0]
        rows.append((word, readings, meaning, brief, int(rank), accents.get((word, first))))
    db.executemany("INSERT OR IGNORE INTO entries VALUES (?, ?, ?, ?, ?, ?)", rows)
    db.execute("CREATE TABLE gloss(word TEXT, lang TEXT, meaning TEXT, brief TEXT, PRIMARY KEY(word, lang)) WITHOUT ROWID")
    for path in sorted(glob.glob(os.path.join(DATA, "meanings", "*.tsv"))):
        lang = os.path.basename(path)[:-4]
        if lang == "en":
            continue
        # Uncommon words keep only their brief meaning in the other languages.
        db.executemany("INSERT OR IGNORE INTO gloss VALUES (?, ?, ?, ?)",
                       ((w, lang, m if w in common else None, b) for w, m, b in tsv(path)))
    return len(rows)


def build_study(db):
    db.execute("CREATE TABLE jlpt(word TEXT PRIMARY KEY, level INTEGER, reading TEXT) WITHOUT ROWID")
    db.executemany("INSERT OR IGNORE INTO jlpt VALUES (?, ?, ?)",
                   ((w, int(level), r) for w, r, level in tsv(os.path.join(DATA, "jlpt", "words.tsv"))))
    db.execute("CREATE INDEX jlpt_level ON jlpt(level)")
    db.execute("CREATE TABLE example(word TEXT PRIMARY KEY, ja TEXT, en TEXT) WITHOUT ROWID")
    db.executemany("INSERT OR IGNORE INTO example VALUES (?, ?, ?)", tsv(os.path.join(DATA, "examples.tsv")))
    db.execute("CREATE TABLE kanji(kanji TEXT PRIMARY KEY, strokes INTEGER, grade INTEGER, jlpt INTEGER, freq INTEGER, "
               "onyomi TEXT, kunyomi TEXT, en TEXT, fr TEXT, es TEXT, pt TEXT) WITHOUT ROWID")
    def number(text):
        return int(text) if text else None
    db.executemany("INSERT OR IGNORE INTO kanji VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
                   ((r[0], number(r[1]), number(r[2]), number(r[3]), number(r[4]), *r[5:11])
                    for r in tsv(os.path.join(DATA, "kanji.tsv")) if len(r) == 11))


def build_bigrams(db):
    """bigram: how often `word` follows `prev` in the corpus; the row with word "" holds
    the total. follow: what to offer after a word, likeliest first."""
    path = os.path.join(DATA, "bigrams.tsv")
    if not os.path.exists(path):
        return 0
    pairs = {}
    totals = {}
    ends = 0
    for prev, word, n in tsv(path):
        n = int(n)
        pairs[(prev, word)] = n
        totals[prev] = totals.get(prev, 0) + n
    db.execute("CREATE TABLE bigram(prev TEXT, word TEXT, n INTEGER, PRIMARY KEY(prev, word)) WITHOUT ROWID")
    db.executemany("INSERT INTO bigram VALUES (?, ?, ?)", ((p, w, n) for (p, w), n in pairs.items()))
    db.executemany("INSERT INTO bigram VALUES (?, '', ?)", totals.items())
    db.execute("CREATE TABLE follow(head TEXT, rest TEXT, rank INTEGER, PRIMARY KEY(head, rank)) WITHOUT ROWID")
    followers = {}
    for (prev, word), n in pairs.items():
        if word == "</s>" or prev in ("", "<s>") or n < 2:
            continue
        followers.setdefault(prev, []).append((n, word))
    rows = []
    for prev, items in followers.items():
        items.sort(key=lambda x: (-x[0], x[1]))
        rows += [(prev, word, rank) for rank, (_, word) in enumerate(items[:12])]
    db.executemany("INSERT INTO follow VALUES (?, ?, ?)", rows)
    # The cost (100 × -ln) of ending a sentence after a word the corpus never saw end one.
    ends = sum(n for (p, w), n in pairs.items() if w == "</s>")
    total = sum(totals.values())
    return len(pairs), ends, total


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        sys.exit(__doc__)
    target = os.path.abspath(args[0])
    if "--if-stale" in sys.argv and not is_stale(target):
        print("Nihongo.sqlite is up to date")
        return
    if not os.path.isdir(MOZC):
        sys.exit("vendor/mozc is missing: run scripts/bootstrap.sh")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    temporary = target + ".tmp"
    if os.path.exists(temporary):
        os.remove(temporary)
    db = sqlite3.connect(temporary)
    db.execute("PRAGMA journal_mode = OFF")
    db.execute("PRAGMA synchronous = OFF")
    print("dictionary:", build_dictionary(db))
    print("connection size:", build_connection(os.path.join(os.path.dirname(target), "connection.bin")))
    print("entries:", build_entries(db))
    build_study(db)
    print("bigrams:", build_bigrams(db))
    db.execute("CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT)")
    db.executemany("INSERT INTO meta VALUES (?, ?)", [("connectionStep", str(CONNECTION_STEP)), ("version", "1")])
    db.commit()
    db.execute("VACUUM")
    db.close()
    os.replace(temporary, target)
    print("wrote", target, os.path.getsize(target) // 1_000_000, "MB")


if __name__ == "__main__":
    main()
