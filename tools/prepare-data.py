#!/usr/bin/env python3
"""Builds the compact data files in data/ from their sources (see data/README.md).

    python3 -I tools/prepare-data.py <sources>

<sources> holds:
  JMdict              the full multilingual JMdict (EDRDG, CC BY-SA 4.0)
  examples.utf        the Tanaka Corpus in JMdict's examples format (CC BY 2.0 FR)
  kanjidic2.xml       KANJIDIC2 (EDRDG, CC BY-SA 4.0)
  jlpt/n1.csv..n5.csv stephenmk/yomitan-jlpt-vocab original_data (Jonathan Waller's lists, CC BY)
  accents.txt         kanjium data/source_files/raw/accents.txt (CC BY-SA 4.0)
  kanji.json          davidluzgouveia/kanji-data (MIT; new JLPT levels)

Writes:
  data/meanings/en.tsv    word, readings, meaning, brief, rank
  data/meanings/<l>.tsv   word, meaning, brief (de, fr, es, ru: JMdict's other glosses)
  data/examples.tsv       word, Japanese sentence, English
  data/jlpt/words.tsv     word, reading, level (5 = N5 ... 1 = N1)
  data/accents.tsv        word, reading, accent (downstep positions, as kanjium)
  data/kanji.tsv          kanji, strokes, grade, jlpt, freq, on, kun, en, fr, es, pt
  data/corpus.txt         the corpus sentences, one per line, for tools/make_bigrams.py
"""
import collections
import csv
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DATA = os.path.join(ROOT, "data")
LANGS = {"ger": "de", "fre": "fr", "spa": "es", "rus": "ru"}
KANA_ONLY = "word usually written using kana alone"
# Search-only, irregular or outdated spellings are never headwords.
SKIP_SPELLING = ("search-only", "irregular", "out-dated", "rarely-used")

MAX_SENSES = 3
MAX_GLOSSES = 3


def rank(priorities):
    """Lower is commoner: news1/ichi1/spec1/gai1 are the top tier, nfXX ranks inside them."""
    best = 99
    for p in priorities:
        if p in ("news1", "ichi1", "spec1", "gai1"):
            best = min(best, 10)
        elif p in ("news2", "ichi2", "spec2", "gai2"):
            best = min(best, 40)
        elif p.startswith("nf"):
            best = min(best, int(p[2:]))
    return best


def senses_text(senses, lang, brief):
    out = []
    for sense in senses:
        glosses = sense.get(lang, [])
        if not glosses:
            continue
        glosses = glosses[:2 if brief else MAX_GLOSSES]
        out.append(", ".join(glosses))
        if brief or len(out) >= MAX_SENSES:
            break
    return "; ".join(out)


def read_jmdict(path):
    entries = []
    for _, elem in ET.iterparse(path, events=("end",)):
        if elem.tag != "entry":
            continue
        seq = int(elem.findtext("ent_seq"))
        kanji = []
        for k in elem.findall("k_ele"):
            info = " ".join(i.text or "" for i in k.findall("ke_inf"))
            if any(s in info for s in SKIP_SPELLING):
                continue
            kanji.append((k.findtext("keb"), rank([p.text for p in k.findall("ke_pri")])))
        readings = []
        for r in elem.findall("r_ele"):
            info = " ".join(i.text or "" for i in r.findall("re_inf"))
            if any(s in info for s in SKIP_SPELLING):
                continue
            restr = [x.text for x in r.findall("re_restr")]
            no_kanji = r.find("re_nokanji") is not None
            readings.append((r.findtext("reb"), rank([p.text for p in r.findall("re_pri")]), restr, no_kanji))
        senses, kana_alone = [], False
        for s in elem.findall("sense"):
            glosses = collections.defaultdict(list)
            for g in s.findall("gloss"):
                lang = g.get("{http://www.w3.org/XML/1998/namespace}lang", "eng")
                if g.text:
                    glosses["en" if lang == "eng" else LANGS.get(lang, lang)].append(g.text)
            misc = " ".join(m.text or "" for m in s.findall("misc"))
            if KANA_ONLY in misc and not senses:
                kana_alone = True
            senses.append(dict(glosses))
        entries.append((seq, kanji, readings, senses, kana_alone))
        elem.clear()
    return entries


def build_meanings(entries):
    """word -> list of (rank, reading, entry senses), commonest first."""
    words = collections.defaultdict(list)
    for seq, kanji, readings, senses, kana_alone in entries:
        if not readings:
            continue
        for keb, k_rank in kanji:
            fitting = [r for r in readings if not r[3] and (not r[2] or keb in r[2])]
            if not fitting:
                continue
            reading = min(fitting, key=lambda r: r[1])
            words[keb].append((min(k_rank, reading[1]), reading[0], senses, seq))
        for reb, r_rank, _, _ in readings:
            # Kana words, and words usually written in kana, are found by their kana too.
            if not kanji or kana_alone:
                words[reb].append((r_rank, reb, senses, seq))
    for word in words:
        words[word].sort(key=lambda x: (x[0], x[3]))
    return words


def write_meanings(words):
    os.makedirs(os.path.join(DATA, "meanings"), exist_ok=True)
    with open(os.path.join(DATA, "meanings", "en.tsv"), "w") as out:
        for word in sorted(words):
            items = words[word]
            readings = list(dict.fromkeys(r for _, r, _, _ in items))[:3]
            best = items[0]
            meaning = senses_text(best[2], "en", brief=False)
            brief = senses_text(best[2], "en", brief=True)
            # Other readings with their own meaning: 上手 じょうず skilful · うわて upper side.
            extra = []
            for r_rank, reading, senses, _ in items[1:3]:
                if reading != best[1]:
                    text = senses_text(senses, "en", brief=True)
                    if text:
                        extra.append(f"({reading}) {text}")
            if extra:
                meaning = " · ".join([meaning] + extra)
            if not meaning:
                continue
            out.write(f"{word}\t{' / '.join(readings)}\t{clean(meaning)}\t{clean(brief)}\t{best[0]}\n")
    for lang in LANGS.values():
        with open(os.path.join(DATA, "meanings", f"{lang}.tsv"), "w") as out:
            for word in sorted(words):
                best = next((item for item in words[word] if any(lang in s for s in item[2])), None)
                if not best:
                    continue
                meaning = senses_text(best[2], lang, brief=False)
                brief = senses_text(best[2], lang, brief=True)
                if meaning:
                    out.write(f"{word}\t{clean(meaning)}\t{clean(brief)}\n")


def clean(text):
    # German glosses carry the noun's gender: "(n) Kreuz". The meaning line has no room for it.
    text = re.sub(r"\((?:m|f|n|pl)\)\s*", "", text)
    # Some German glosses number their senses: "(1) essen".
    text = re.sub(r"\(\d+\)\s*", "", text)
    return text.replace("\t", " ").replace("\n", " ")


def write_examples(path, words):
    """One example per word: a sentence the corpus marks as a good example of it,
    else the shortest of a learner's length. Also writes the corpus for the bigrams."""
    best = {}
    sentences = []
    current = None
    with open(path) as source:
        for line in source:
            if line.startswith("A: "):
                body = line[3:].rstrip("\n")
                ja, _, en = body.partition("\t")
                en = re.sub(r"#ID=.*$", "", en).strip()
                current = (ja.strip(), en)
                sentences.append(ja.strip())
            elif line.startswith("B: ") and current:
                ja, en = current
                if not (6 <= len(ja) <= 40):
                    continue
                for token in line[3:].split():
                    base = re.split(r"[(\[{~]", token)[0]
                    if base not in words:
                        continue
                    good = "~" in token
                    score = (0 if good else 1, abs(len(ja) - 16))
                    if base not in best or score < best[base][0]:
                        best[base] = (score, ja, en)
    with open(os.path.join(DATA, "examples.tsv"), "w") as out:
        for word in sorted(best):
            _, ja, en = best[word]
            out.write(f"{word}\t{clean(ja)}\t{clean(en)}\n")
    with open(os.path.join(DATA, "corpus.txt"), "w") as out:
        for ja in sentences:
            out.write(ja + "\n")
    return len(best), len(sentences)


def write_jlpt(folder, entries):
    by_seq = {}
    for seq, kanji, readings, _, _ in entries:
        by_seq[seq] = (kanji, readings)
    os.makedirs(os.path.join(DATA, "jlpt"), exist_ok=True)
    rows = {}
    for level in (5, 4, 3, 2, 1):
        with open(os.path.join(folder, f"n{level}.csv")) as source:
            for row in csv.DictReader(source):
                word = row["kanji"] or row["kana"]
                if word and word not in rows:
                    rows[word] = (row["kana"], level)
    with open(os.path.join(DATA, "jlpt", "words.tsv"), "w") as out:
        for word, (kana, level) in sorted(rows.items(), key=lambda kv: (-kv[1][1], kv[0])):
            out.write(f"{word}\t{kana}\t{level}\n")
    return len(rows)


def write_accents(path, words):
    kept = 0
    with open(path) as source, open(os.path.join(DATA, "accents.tsv"), "w") as out:
        for line in source:
            parts = line.rstrip("\n").split("\t")
            if len(parts) != 3 or parts[0] not in words:
                continue
            out.write("\t".join(parts) + "\n")
            kept += 1
    return kept


def write_kanji(path, new_levels):
    rows = []
    for _, elem in ET.iterparse(path, events=("end",)):
        if elem.tag != "character":
            continue
        literal = elem.findtext("literal")
        misc = elem.find("misc")
        grade = misc.findtext("grade") or ""
        strokes = misc.findtext("stroke_count") or ""
        freq = misc.findtext("freq") or ""
        jlpt = str(new_levels.get(literal, "")) if new_levels.get(literal) else ""
        on, kun = [], []
        meanings = collections.defaultdict(list)
        rm = elem.find("reading_meaning")
        if rm is not None:
            for group in rm.findall("rmgroup"):
                for r in group.findall("reading"):
                    if r.get("r_type") == "ja_on":
                        on.append(r.text)
                    elif r.get("r_type") == "ja_kun":
                        kun.append(r.text)
                for m in group.findall("meaning"):
                    meanings[m.get("m_lang", "en")].append(m.text)
        elem.clear()
        if not (on or kun):
            continue
        rows.append((literal, strokes, grade, jlpt, freq, "、".join(on[:6]), "、".join(kun[:8]),
                     ", ".join(meanings["en"][:5]), ", ".join(meanings["fr"][:5]),
                     ", ".join(meanings["es"][:5]), ", ".join(meanings["pt"][:5])))
    with open(os.path.join(DATA, "kanji.tsv"), "w") as out:
        for row in rows:
            out.write("\t".join(clean(x) for x in row) + "\n")
    return len(rows)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    entries = read_jmdict(os.path.join(src, "JMdict"))
    words = build_meanings(entries)
    write_meanings(words)
    print("meanings:", len(words))
    print("examples, corpus sentences:", write_examples(os.path.join(src, "examples.utf"), words))
    print("jlpt words:", write_jlpt(os.path.join(src, "jlpt"), entries))
    print("accents:", write_accents(os.path.join(src, "accents.txt"), words))
    levels = {k: v.get("jlpt_new") for k, v in json.load(open(os.path.join(src, "kanji.json"))).items()}
    print("kanji:", write_kanji(os.path.join(src, "kanjidic2.xml"), levels))


if __name__ == "__main__":
    main()
