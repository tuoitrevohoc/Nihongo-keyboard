#!/usr/bin/env python3
"""Reference for Shared/Deinflector.swift (the same rules, in the same order), and its test:

    python3 -I tools/deinflect.py Generated/Nihongo.sqlite
"""
import re
import sqlite3
import sys

GODAN = [("く", "き", "か", "け", "こ", "いて", "いた"), ("ぐ", "ぎ", "が", "げ", "ご", "いで", "いだ"),
         ("す", "し", "さ", "せ", "そ", "して", "した"), ("つ", "ち", "た", "て", "と", "って", "った"),
         ("ぬ", "に", "な", "ね", "の", "んで", "んだ"), ("ぶ", "び", "ば", "べ", "ぼ", "んで", "んだ"),
         ("む", "み", "ま", "め", "も", "んで", "んだ"), ("る", "り", "ら", "れ", "ろ", "って", "った"),
         ("う", "い", "わ", "え", "お", "って", "った")]
POLITE = ["ます", "ました", "ません", "ませんでした", "ましょう", "まして"]


def make_rules():
    rules = []
    for u, i, a, e, o, te, ta in GODAN:
        rules += [(i + x, u) for x in POLITE]
        rules += [(i + "たい", u), (i + "ながら", u), (i + "そう", u), (te, u), (ta, u), (ta + "ら", u),
                  (a + "ない", u), (a + "ず", u), (a + "れる", u), (a + "せる", u), (e + "る", u), (e + "ば", u), (o + "う", u)]
    rules += [(x, "る") for x in POLITE]
    rules += [("たい", "る"), ("ながら", "る"), ("そう", "る"), ("て", "る"), ("た", "る"), ("たら", "る"),
              ("ない", "る"), ("ず", "る"), ("られる", "る"), ("させる", "る"), ("れば", "る"), ("よう", "る"),
              ("ている", "て"), ("ています", "て"), ("ていた", "て"), ("ていました", "て"), ("てる", "て"),
              ("でいる", "で"), ("でいます", "で"), ("でいた", "で"), ("でる", "で"),
              ("てしまう", "て"), ("てしまった", "て"), ("ちゃう", "る"), ("ちゃった", "る"),
              ("ておく", "て"), ("てみる", "て"), ("てください", "て"), ("でください", "で"),
              ("なかった", "ない"), ("なくて", "ない"), ("なければ", "ない"), ("ないで", "ない")]
    for x in POLITE:
        rules += [("し" + x, "する"), ("き" + x, "くる"), ("来" + x, "来る")]
    rules += [("して", "する"), ("した", "する"), ("しない", "する"), ("しよう", "する"), ("させる", "する"),
              ("される", "する"), ("したい", "する"), ("すれば", "する"), ("しながら", "する"),
              ("きて", "くる"), ("きた", "くる"), ("こない", "くる"), ("こよう", "くる"), ("これる", "くる"),
              ("来て", "来る"), ("来た", "来る"), ("来ない", "来る"), ("来よう", "来る"), ("来れる", "来る"),
              ("行って", "行く"), ("行った", "行く"), ("いって", "いく"), ("いった", "いく")]
    rules += [("かった", "い"), ("くない", "い"), ("くなかった", "い"), ("くて", "い"), ("ければ", "い"),
              ("く", "い"), ("さ", "い"), ("そう", "い"), ("すぎる", "い"), ("かったら", "い"),
              ("くありません", "い"), ("いです", "い"), ("よかった", "いい"), ("よくない", "いい"), ("よくて", "いい")]
    rules += [("な", ""), ("に", ""), ("だ", ""), ("です", ""), ("でした", ""), ("だった", ""), ("では", ""),
              ("じゃない", ""), ("ではない", ""), ("ではありません", ""), ("じゃありません", "")]
    return [r for _, r in sorted(enumerate(rules), key=lambda x: (-len(x[1][0]), x[0]))]


RULES = make_rules()
KANJI = re.compile(r"[一-鿿々]")


def bases(text):
    out, seen, frontier = [], {text}, [(text, [])]
    for _ in range(3):
        nxt = []
        for word, steps in frontier:
            for frm, to in RULES:
                # Endings spelled with their kanji (行った) may be the whole word.
                if word.endswith(frm) and (len(word) > len(frm) or KANJI.search(frm)):
                    new = word[:-len(frm)] + to
                    if new and new not in seen:
                        seen.add(new)
                        item = (new, steps + [(frm, to)])
                        out.append(item)
                        nxt.append(item)
        frontier = nxt
        if not frontier:
            break
    return out


def kana_ending(text, base):
    """来 reads き, こ or く by what follows it; 行 reads い."""
    if not text.startswith(("来", "行")):
        return text
    if text[0] == "行":
        return "い" + text[1:]
    if base:
        return "く" + text[1:]
    return ("こ" if text[1:2] in ("な", "よ", "れ") else "き") + text[1:]


def surface_reading(base_reading, steps):
    reading = base_reading
    for frm, to in reversed(steps):
        frm, to = kana_ending(frm, False), kana_ending(to, True)
        if KANJI.search(frm) or KANJI.search(to) or not reading.endswith(to):
            return None
        reading = reading[:len(reading) - len(to)] + frm
    return reading


def main():
    db = sqlite3.connect(sys.argv[1])

    def entry(word):
        return db.execute("SELECT reading FROM entries WHERE word = ?", (word,)).fetchone()
    cases = {"食べました": ("食べる", "たべました"), "書いて": ("書く", "かいて"), "飲んだ": ("飲む", "のんだ"),
             "高かった": ("高い", "たかかった"), "行った": ("行く", "いった"), "勉強しています": (None, None),
             "見せたい": ("見せる", "みせたい"), "話せる": ("話す", "はなせる"), "静かな": ("静か", "しずかな"),
             "来ました": ("来る", "きました"), "読まない": ("読む", "よまない"), "待って": ("待つ", "まって"),
             "泳いで": ("泳ぐ", "およいで"), "寒くない": ("寒い", "さむくない"), "食べている": ("食べる", "たべている")}
    bad = 0
    for text, (want, want_reading) in cases.items():
        found = next(((w, s) for w, s in bases(text) if entry(w)), None)
        got = found[0] if found else None
        reading = surface_reading(entry(got)[0].split(" / ")[0], found[1]) if found else None
        if got != want or reading != want_reading:
            bad += 1
            print("FAIL", text, got, reading, "want", want, want_reading)
    print("deinflect ok" if not bad else f"{bad} failures")


if __name__ == "__main__":
    main()
