# Nihongo – Japanese Learning Keyboard

An iOS keyboard for writing Japanese, built the way [Zhong](https://github.com/tuoitrevohoc/Zhong-keyboard)
is built for Mandarin, with every Zhong feature carried over to Japanese. Everything runs on the
device. Full Access is optional: typing and word meanings work without it, sentence translation needs it.

- **Romaji to kana to kanji**: type romaji on QWERTY and the kana appear as you go (konnichiha →
  こんにちは, kitte → きって, ra-menn → らーめん); the bar converts the whole sentence to kanji with
  Nihongo's own search over Mozc's open dictionary (word costs, part-of-speech connection costs and
  word pairs from the Tanaka Corpus). A line above the candidates shows the sentence (its key word in
  bold) and a translation of the whole sentence by Apple Translation (iOS 26), or the key word's short
  meaning until then; the ⌄ button lists every candidate with its reading and meaning. Picking a word
  that covers only the start of the reading leaves the rest to convert, as on the desktop.
- **Meanings** from JMdict in English, German, French, Spanish and Russian, following the phone's
  language unless chosen in the app; the other languages (Vietnamese, Korean, Chinese, Thai,
  Indonesian, Portuguese) show the English meaning, with the app and grammar notes in that language.
- **Readings** in kana or romaji (a setting), with **pitch accent** (たべる ⁽²⁾) from Kanjium.
- **Next-word prediction**: after a word is written, the bar offers the words that usually follow it.
- **Learning from picks**: a candidate you pick comes first next time in that place (counts only,
  never sentences; switch off or forget in the app).
- **Typing slips**: a romaji letter one key off (gakudei for gakusei) is caught and its fix offered
  second on the bar and in the review.
- **Writing assistant**: the tiles along the top open a full-keyboard panel for analysis, lookup,
  grammar and handwriting. Analysis puts the grammar check, natural phrasing, politeness and the
  sentence split into words on one page.
- **Lookup**: the sentence being written, the selection, or any candidate (hold it): each word in its
  dictionary form (食べました → 食べる), reading, pitch accent, JLPT level and meaning, then each kanji
  with its on and kun readings.
- **Grammar review**: common learner mistakes in the current sentence, with a one-tap fix where it is
  safe (大きいな家, 楽しいでした, 猫を好きです, 図書館に勉強します, 書きて, 三個の本…), and the grammar
  points the sentence uses (〜ている, 〜たい, 〜ので, 〜たことがある, keigo…) with JLPT levels.
  With Apple Intelligence on (iOS 26), Apple's on-device model also checks the sentence; its findings
  sit below the rules'.
- **Natural phrasing** and **politeness (keigo)**: Apple's on-device model suggests a more natural way
  to say the sentence, and judges how it sounds to a friend, colleague, boss or customer, with a
  politer version to use.
- **Translate**: the line you wrote with another keyboard, turned into Japanese with a tap (Pro).
- **Handwriting**: draw a kana or kanji; it is matched against KanjiVG's strokes of about 7,000 characters.

The container app walks through setup on first run (add the keyboard, Full Access, meaning language,
try it) and has the same keyboard to try, a dictionary (search by romaji, kana, kanji or handwriting;
JLPT levels, examples, kanji breakdown, My words) and a grammar checker with the JLPT grammar library.

## Free and Pro

As in Zhong. Free: typing and conversion, next-word prediction, word meanings, lookup, handwriting and
the rule-based grammar review. Nihongo Pro (StoreKit 2: `com.banhtieu.nihongo.pro.yearly` and
`.lifetime`): sentence translation, translated candidates, meanings under candidates, the on-device
model's grammar check, natural phrasing and the politeness check.

The app asks StoreKit and writes the date Pro runs until to the shared keychain
(`Shared/NihongoPro.swift`); the keyboard only reads it. Debug builds have Pro on, with a Test Nihongo
Pro switch in Settings. `StoreKit/Nihongo.storekit` provides test products when run from Xcode.

## Build

Requires Xcode, Python 3 and XcodeGen (`brew install xcodegen`). No Rust: unlike Zhong, Nihongo has no
KeyIn engine — romaji is a table (`Shared/Romaji.swift`) and conversion is Swift (`Shared/NihongoDictionary.swift`).

```sh
git clone https://github.com/tuoitrevohoc/Nihongo-keyboard.git
cd Nihongo-keyboard
./scripts/bootstrap.sh     # fetches Mozc's open dictionary, builds the database, generates the project
open Nihongo.xcodeproj
```

Then in Settings › General › Keyboard › Keyboards › Add New Keyboard…, add **Nihongo**.

## How conversion works

`Shared/NihongoDictionary.swift` and its Python twin `tools/engine.py` split the kana into dictionary
words and keep the cheapest paths (a beam of 16 per position). A path costs each word's own cost, Mozc's
connection cost between the two words' parts of speech (`Generated/connection.bin`, a 2672×2672 matrix
in one byte per cell, memory-mapped), minus a bonus when the corpus often has the two words together
and when you picked them before. Measured with `tools/test_conversion.py`:

| | first conversion right |
| --- | --- |
| Mozc's own quality regression tests (789 cases, many deliberately hard) | 73.5% |
| Held-out Tanaka Corpus phrases (3,000), exact | 64.7% (79.2% of characters) |

Most held-out misses are spelling variants (分かった / わかった, 痘痕も靨 / あばたもえくぼ).

## Layout

| Path | |
| --- | --- |
| `Shared/` | Keyboard view, composer and romaji, dictionary and conversion, grammar, handwriting, Apple Intelligence features |
| `Keyboard/` | The keyboard extension |
| `App/` | The container app |
| `data/` | Compact data files and their sources (see `data/README.md`) |
| `scripts/` | `bootstrap.sh`, `build-db.py` (run by Xcode before each build) |
| `tools/` | Data preparation and the Python reference implementations and tests |
| `vendor/mozc` | Mozc's open dictionary, fetched by `bootstrap.sh` (not committed) |

## Checks

```sh
python3 -I tools/romaji.py                                  # romaji rules
python3 -I tools/deinflect.py Generated/Nihongo.sqlite      # dictionary forms
python3 -I tools/test_conversion.py Generated/Nihongo.sqlite --heldout data/heldout.tsv
python3 -I tools/test_grammar.py                            # rules, fixes and false alarms on native text
python3 -I tools/make_handwriting.py <kanjivg>/kanji --test 150
```

The Swift tests (`Tests/`) cover the same ground in Xcode.

## Licenses

The code follows Zhong's. Data licenses are listed in `data/README.md` and shown in the app's About
screen: JMdict, KANJIDIC2 and Kanjium are CC BY-SA 4.0, KanjiVG CC BY-SA 3.0, the Tanaka Corpus
CC BY 2.0 FR, Mozc's dictionary BSD-3-Clause with the IPAdic notice.

## Building without a signed-in Xcode

As in Zhong, the App Group needs a provisioning profile Xcode creates for a signed-in account. Without
one, build with the team's wildcard profile and the shared keychain instead:

```bash
xcodebuild -project Nihongo.xcodeproj -scheme Nihongo -destination 'generic/platform=iOS' \
  -derivedDataPath build CODE_SIGN_ENTITLEMENTS=$PWD/scripts/dev.entitlements build
```
