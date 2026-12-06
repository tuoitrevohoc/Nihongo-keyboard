#!/usr/bin/env python3
"""Checks data/grammar.json as Shared/Grammar.swift uses it.

    python3 -I tools/test_grammar.py [--show]

1. Each mistake rule matches its wrong sentences, leaves its right ones alone, and
   its fix turns the wrong sentence into one the rule no longer flags.
2. Each grammar point finds itself in its own library examples.
3. Native sentences (data/corpus.txt, the Tanaka Corpus) are hardly ever flagged:
   every rule's false alarms on 30,000 of them are counted.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def python_template(template):
    return re.sub(r"\\(\d)", r"\\g<\1>", template)


def apply_fix(rule, match):
    if rule.get("fixes"):
        return rule["fixes"].get(match.group(0))
    if rule.get("fix") is not None:
        return match.expand(python_template(rule["fix"]))
    return None


def counter_findings(counters, text):
    regex = re.compile(f"({counters['numbers']})([{counters['counters']}])の")
    found = []
    for match in regex.finditer(text):
        rest = text[match.end():]
        for length in range(4, 0, -1):
            noun = rest[:length]
            allowed = counters["nouns"].get(noun)
            # The noun must be the whole word: 牛 is not 牛乳.
            if allowed is None or re.match(r"[一-鿿々]", rest[length:length + 1]):
                continue
            allowed = allowed.split("|")
            # つ counts anything: 一つの家 is fine.
            if match.group(2) != "つ" and match.group(2) not in allowed:
                found.append((match.group(0) + noun, match.group(1) + allowed[0] + "の" + noun))
            break
    return found


def main():
    show = "--show" in sys.argv
    data = json.load(open(os.path.join(ROOT, "data", "grammar.json")))
    failures = 0
    for rule in data["issues"]:
        regex = re.compile(rule["regex"])
        for sentence in rule["bad"]:
            match = regex.search(sentence)
            if not match:
                failures += 1
                print("MISSED", rule["id"], sentence)
                continue
            fix = apply_fix(rule, match)
            if fix is not None:
                fixed = sentence[:match.start()] + fix + sentence[match.end():]
                if regex.search(fixed):
                    failures += 1
                    print("FIX STILL FLAGGED", rule["id"], sentence, "→", fixed)
                elif show:
                    print(f"  {rule['id']}: {sentence} → {fixed}")
        for sentence in rule["good"]:
            if regex.search(sentence):
                failures += 1
                print("FALSE ALARM", rule["id"], sentence)
    library = json.load(open(os.path.join(ROOT, "data", "jlpt", "jlpt-grammar.json")))
    patterns = {p["id"]: re.compile(p["regex"]) for p in data["patterns"]}
    for point in library:
        for example in point["examples"]:
            if not patterns[point["id"]].search(example["ja"]):
                failures += 1
                print("POINT MISSES ITS EXAMPLE", point["id"], example["ja"])
    for text, want in [("三個の本を買った", "三冊の本"), ("二本の猫", "二匹の猫"), ("三冊の本", None)]:
        found = counter_findings(data["counters"], text)
        got = found[0][1] if found else None
        if got != want:
            failures += 1
            print("COUNTER", text, got, want)
    # Native sentences: how often does each rule cry wolf?
    alarms = {}
    total = 0
    with open(os.path.join(ROOT, "data", "corpus.txt")) as corpus:
        for number, line in enumerate(corpus):
            if number >= 30000:
                break
            total += 1
            for rule in data["issues"]:
                match = re.search(rule["regex"], line)
                if match:
                    alarms.setdefault(rule["id"], []).append(line.strip())
            if counter_findings(data["counters"], line):
                alarms.setdefault("counter", []).append(line.strip())
    flagged = sum(len(v) for v in alarms.values())
    print(f"Native sentences flagged: {flagged}/{total} ({100 * flagged / total:.2f}%)")
    for rule, lines in sorted(alarms.items(), key=lambda kv: -len(kv[1])):
        print(f"  {rule}: {len(lines)}" + (f"  e.g. {lines[0]}" if lines else ""))
        if show:
            for line in lines[1:6]:
                print("      ", line)
    print("grammar ok" if not failures else f"{failures} failures")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
