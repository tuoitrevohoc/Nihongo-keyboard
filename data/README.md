# Data

| File | What | Source | License |
| --- | --- | --- | --- |
| `meanings/en.tsv` | Word → readings, concise and brief English meaning, commonness | [JMdict](https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project) (EDRDG), via [jisho-data](https://github.com/Kimtaro/jisho-data) | CC BY-SA 4.0 |
| `meanings/de.tsv`, `fr.tsv`, `es.tsv`, `ru.tsv` | Word → concise and brief meaning | JMdict's German, French, Spanish and Russian glosses | CC BY-SA 4.0 |
| `examples.tsv` | Word → one example sentence and its English | [Tanaka Corpus](https://tatoeba.org) in JMdict's examples file | CC BY 2.0 FR |
| `jlpt/words.tsv` | Word → reading, JLPT level (5 = N5) | Jonathan Waller's JLPT lists via [stephenmk/yomitan-jlpt-vocab](https://github.com/stephenmk/yomitan-jlpt-vocab) | CC BY |
| `accents.tsv` | Word, reading → pitch accent (downstep positions) | [Kanjium](https://github.com/mifunetoshiro/kanjium) `accents.txt` | CC BY-SA 4.0 |
| `kanji.tsv` | Kanji → strokes, grade, JLPT, frequency, on/kun readings, meanings (en, fr, es, pt) | KANJIDIC2 (EDRDG); JLPT levels from [kanji-data](https://github.com/davidluzgouveia/kanji-data) (MIT) | CC BY-SA 4.0 |
| `handwriting.bin` | Strokes of 6,984 kana and kanji, 5 points per stroke, scaled to 0–255 | [KanjiVG](https://kanjivg.tagaini.net) | CC BY-SA 3.0 |
| `bigrams.tsv` | Word-pair counts (which word follows which) for ranking conversions and predicting; counts only, no text | Tanaka Corpus, split into Mozc's words | CC BY 2.0 FR |
| `grammar.json`, `jlpt/jlpt-grammar.json` | Grammar review rules and the JLPT grammar library, in English and Vietnamese | Written for Nihongo, `tools/make_grammar.py` | Same as this project |

The conversion dictionary is not in `data/`: `scripts/bootstrap.sh` fetches Mozc's open dictionary
(`vendor/mozc/src/data/dictionary_oss`: IPAdic with Google's additions, BSD-3-Clause and the IPAdic
licence) and `scripts/build-db.py` builds it into `Generated/Nihongo.sqlite` with everything above,
and the part-of-speech connection costs into `Generated/connection.bin`. Rare proper nouns are left
out to keep the database near 90 MB.

## Regenerating

Put these in a folder:

- `JMdict`, `examples.utf`, `kanjidic2.xml` from https://github.com/Kimtaro/jisho-data (`data/`)
- `jlpt/n1.csv` … `jlpt/n5.csv` from https://github.com/stephenmk/yomitan-jlpt-vocab (`original_data/`)
- `accents.txt` from https://github.com/mifunetoshiro/kanjium (`data/source_files/raw/`)
- `kanji.json` from https://github.com/davidluzgouveia/kanji-data

then run, in order:

```sh
python3 -I tools/prepare-data.py <folder>                    # meanings, examples, JLPT, accents, kanji, corpus.txt
python3 -I scripts/build-db.py Generated/Nihongo.sqlite      # needs vendor/mozc (scripts/bootstrap.sh)
python3 -I tools/make_bigrams.py Generated/Nihongo.sqlite --holdout   # bigrams.tsv and heldout.tsv
python3 -I scripts/build-db.py Generated/Nihongo.sqlite      # again, with the word pairs
python3 -I tools/make_grammar.py
python3 -I tools/make_handwriting.py <kanjivg checkout>/kanji --test 150
```

`--holdout` keeps every fifth corpus phrase out of the counts and writes it to `heldout.tsv` for
`tools/test_conversion.py --heldout`; a release build counts everything (run without it).
