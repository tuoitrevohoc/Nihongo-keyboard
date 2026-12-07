import Foundation
import SQLite3

/// Read-only access to Nihongo.sqlite and connection.bin (built by scripts/build-db.py):
/// the conversion dictionary, meanings, readings, pitch accents, JLPT levels,
/// examples, kanji and next-word predictions. Every query is a primary-key lookup
/// or range scan, so nothing is loaded up front; the connection matrix is mapped.
final class NihongoDictionary {
    struct Entry: Equatable {
        /// The dictionary form: 食べる.
        var word: String
        /// As written in the text it was found in: 食べました. The word itself otherwise.
        var surface: String
        /// Kana readings, commonest first: "じょうず / うわて".
        var reading: String?
        /// A few common senses (JMdict), and one or two for the meaning line.
        var english: String?
        var englishBrief: String?
        /// Pitch accent of the first reading: downstep positions, "0" for flat (kanjium).
        var accent: String?
        /// Lower is commoner (JMdict priorities; 99 for the rest).
        var rank: Int = 99
        /// Meanings in the other languages, from the `gloss` table, keyed by
        /// GlossLanguage.rawValue. Missing languages fall back on English.
        var others: [String: Gloss] = [:]

        struct Gloss: Equatable {
            var meaning: String?
            var brief: String?
        }

        func meaning(_ language: GlossLanguage) -> String? {
            language == .english ? english : others[language.rawValue]?.meaning ?? others[language.rawValue]?.brief ?? english
        }

        func brief(_ language: GlossLanguage) -> String? {
            guard language != .english, let gloss = others[language.rawValue] else { return englishBrief ?? english }
            return gloss.brief ?? gloss.meaning ?? englishBrief
        }

        /// The first (commonest) reading.
        var firstReading: String? {
            reading?.components(separatedBy: " / ").first.map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }

    static let shared = NihongoDictionary()

    private var db: OpaquePointer?
    private var statements: [String: OpaquePointer] = [:]
    private var entryCache: [String: Entry?] = [:]
    private let lock = NSLock()
    private var connection: Data?
    private var connectionSize = 0
    private var connectionStep = 60

    var isAvailable: Bool { db != nil }

    private init() {
        guard let url = Self.locate("Nihongo", "sqlite") else { return }
        // immutable=1: the file never changes, so SQLite skips locking and journals.
        let uri = "file:\(url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path)?immutable=1"
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) != SQLITE_OK {
            db = nil
        }
        if let url = Self.locate("connection", "bin"),
           let data = try? Data(contentsOf: url, options: .alwaysMapped), data.count > 6,
           data.prefix(4) == Data("NHC1".utf8) {
            let size = Int(data[data.startIndex + 4]) | Int(data[data.startIndex + 5]) << 8
            if data.count >= 6 + size * size {
                connection = data
                connectionSize = size
            }
        }
        query("SELECT value FROM meta WHERE key = 'connectionStep'", []) { row in
            connectionStep = row.text(0).flatMap { Int($0) } ?? 60
            return false
        }
        query("SELECT id FROM pos WHERE name = '名詞,一般,*,*,*,*,*'", []) { row in
            unknownID = row.text(0).flatMap { Int($0) } ?? 0
            return false
        }
    }

    /// The keyboard extension bundles the data; the container app reads the
    /// extension's copy instead of carrying a second one.
    private static func locate(_ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext) { return url }
        let plugins = Bundle.main.builtInPlugInsURL?.appendingPathComponent("NihongoKeyboard.appex")
        return plugins.flatMap { Bundle(url: $0)?.url(forResource: name, withExtension: ext) }
    }

    // MARK: Entries

    func entry(_ word: String) -> Entry? {
        lock.lock(); defer { lock.unlock() }
        return lockedEntry(word)
    }

    /// Callers hold `lock`.
    private func lockedEntry(_ word: String) -> Entry? {
        if let hit = entryCache[word] { return hit }
        var result: Entry?
        query("SELECT reading, en, en_short, accent, rank FROM entries WHERE word = ?", [word]) { row in
            result = Entry(word: word, surface: word, reading: row.text(0), english: row.text(1),
                           englishBrief: row.text(2), accent: row.text(3), rank: row.text(4).flatMap { Int($0) } ?? 99)
            return false
        }
        if result != nil {
            query("SELECT lang, meaning, brief FROM gloss WHERE word = ?", [word]) { row in
                if let lang = row.text(0) { result?.others[lang] = Entry.Gloss(meaning: row.text(1), brief: row.text(2)) }
                return true
            }
        }
        if entryCache.count > 4000 { entryCache.removeAll() }
        entryCache[word] = result
        return result
    }

    /// One or two senses, short enough for the meaning line.
    func gloss(_ word: String, _ language: GlossLanguage) -> String? {
        entry(word)?.brief(language) ?? segment(word).last.flatMap { $0.surface == word ? $0.brief(language) : nil }
    }

    /// Words likely to follow the Japanese text just before the cursor. The
    /// longest recent ending that the corpus knows comes first.
    func predictions(after text: String, limit: Int = 12) -> [String] {
        let tail = Array(text.reversed().prefix { $0.isJapanese }.reversed())
        guard !tail.isEmpty else { return [] }
        var seen = Set<String>(), result: [String] = []
        lock.lock(); defer { lock.unlock() }
        for length in stride(from: min(4, tail.count), through: 1, by: -1) {
            let head = String(tail.suffix(length))
            query("SELECT rest FROM follow WHERE head = ? ORDER BY rank", [head]) { row in
                if let rest = row.text(0), rest != Search.end, seen.insert(rest).inserted { result.append(rest) }
                return result.count < limit
            }
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: Conversion

    /// What typing offers for a kana reading: the likeliest sentence, other
    /// conversions of all of it, the kana as typed, then words over the start of
    /// the reading (the rest stays to be typed). `consumed` is how many kana of
    /// the reading the text stands for; `words` are its dictionary words, for learning.
    struct Candidate: Equatable {
        var text: String
        var consumed: Int
        var words: [String]
        /// The kana it stands for.
        var reading: String
        /// An emoji or English word on the bar: written in place of all that was
        /// typed, pending letters included, and not learned.
        var replacesAll = false
    }

    private struct Path {
        var cost: Int
        var text: String
        var last: String
        var rid: Int
        var words: [String]
    }

    private typealias Word = (cost: Int, word: String, lid: Int, rid: Int)

    /// Tuning, shared with tools/engine.py (measured by tools/test_conversion.py).
    private enum Search {
        static let longest = 16       // kana in one word
        static let beam = 16          // best paths kept per position
        static let words = 40         // words tried per reading
        static let nBest = 5          // whole-reading conversions after the best
        static let unknownCost = 9000 // a kana no word covers, standing alone
        static let pairWeight = 150.0 // cost units per ln(1 + times the corpus has the pair)
        static let pairLimit = 1500   // the most a pair can take off
        static let learnBase = 3000   // what one pick takes off: enough to put it first next time
        static let learnWeight = 700.0 // and per ln(times picked) after that
        static let end = "</s>"
        /// A one-key slip must make the sentence this much likelier.
        static let slipMargin = 1500
    }

    private var unknownID = 0

    /// The person's picks, mixed into `step`. Tests swap in their own.
    var learned = LearnedWords.shared {
        didSet { forgetLattice() }
    }

    private var exactCache: [String: [Word]] = [:]
    private var followCache: [String: [String: Int]] = [:]
    /// Best paths over each prefix of `latticeKey`, reused while typing on.
    private var latticeKey: [Character] = []
    private var lattice: [[Path]] = []

    func candidates(_ reading: String, limit: Int = 40) -> [Candidate] {
        let key = Array(reading)
        guard !key.isEmpty, key.count <= 64, key.allSatisfy({ $0.isHiragana || $0.isKatakana }) else { return [] }
        lock.lock(); defer { lock.unlock() }
        guard db != nil else { return [] }
        let n = key.count
        // Column i depends only on the kana before it, so the shared start is kept.
        let common = zip(latticeKey, key).prefix { $0 == $1 }.count
        if lattice.isEmpty { lattice = [[Path(cost: 0, text: "", last: "", rid: 0, words: [])]] }
        lattice.removeLast(max(0, lattice.count - (common + 1)))
        latticeKey = key
        while lattice.count <= n { lattice.append(column(key, end: lattice.count, lattice)) }

        var result: [Candidate] = []
        var seen = Set<String>()
        func add(_ text: String, _ consumed: Int, _ words: [String]) {
            guard result.count < limit, seen.insert(text).inserted else { return }
            result.append(Candidate(text: text, consumed: consumed, words: words, reading: String(key.prefix(consumed))))
        }
        let finals = lattice[n].map { (cost: ending($0), path: $0) }.sorted { ($0.cost, $0.path.text) < ($1.cost, $1.path.text) }
        let best = finals.first?.path
        for item in finals.prefix(Search.nBest + 1) { add(item.path.text, n, item.path.words) }
        add(reading, n, [reading])
        add(Romaji.katakana(reading), n, [Romaji.katakana(reading)])
        // Words over the start: those starting the best sentence (longest first), then by cost.
        var pool: [(tier: Int, score: Int, word: String, end: Int)] = []
        for end in stride(from: min(n, Search.longest), through: 1, by: -1) {
            for word in exact(String(key[0..<end])).prefix(12) {
                let starts = best?.words.first == word.word
                pool.append((starts ? 0 : 1, starts ? -end : word.cost - 300 * end, word.word, end))
            }
        }
        pool.sort { ($0.tier, $0.score, $0.word) < ($1.tier, $1.score, $1.word) }
        for item in pool { add(item.word, item.end, [item.word]) }
        return result
    }

    /// Best paths over key[0..<end].
    private func column(_ key: [Character], end: Int, _ lattice: [[Path]]) -> [Path] {
        var found: [String: Path] = [:]
        var start = end - 1
        while start >= max(0, end - Search.longest) {
            let paths = lattice[start]
            if !paths.isEmpty {
                let segment = String(key[start..<end])
                var words = exact(segment)
                if words.isEmpty, end - start == 1 { words = [(Search.unknownCost, segment, unknownID, unknownID)] }
                for word in words {
                    for path in paths {
                        let total = path.cost + connectionCost(path.rid, word.lid) + word.cost - bonus(after: path.last, word.word)
                        let text = path.text + word.word
                        // One path per text, last word and its part of speech: what follows depends on all three.
                        let state = text + "\u{1}" + word.word + "\u{1}" + String(word.rid)
                        if let old = found[state], old.cost <= total { continue }
                        found[state] = Path(cost: total, text: text, last: word.word, rid: word.rid, words: path.words + [word.word])
                    }
                }
            }
            start -= 1
        }
        let sorted = found.values.sorted { ($0.cost, $0.text) < ($1.cost, $1.text) }
        return Array(sorted.prefix(Search.beam))
    }

    /// Mozc's cost of a word with left id `left` after one with right id `right`.
    private func connectionCost(_ right: Int, _ left: Int) -> Int {
        guard let connection, right < connectionSize, left < connectionSize else { return 0 }
        return Int(connection[connection.startIndex + 6 + right * connectionSize + left]) * connectionStep
    }

    /// What the corpus (word pairs) and the person's picks take off a word's cost after `previous`.
    /// Picks count at the start of a reading too ("" before the first word); the corpus only after a word.
    private func bonus(after previous: String, _ word: String) -> Int {
        var bonus = 0
        if !previous.isEmpty, let n = followers(previous)[word], n > 0 {
            bonus += min(Search.pairLimit, Int(Search.pairWeight * log(1 + Double(n))))
        }
        if let picks = learned.after(previous)?[word], picks > 0 {
            bonus += Search.learnBase + Int(Search.learnWeight * log(Double(picks)))
        }
        return bonus
    }

    /// The cost of ending the sentence after a path.
    private func ending(_ path: Path) -> Int {
        var cost = path.cost + connectionCost(path.rid, 0)
        if !path.last.isEmpty, let n = followers(path.last)[Search.end], n > 0 {
            cost -= min(Search.pairLimit, Int(Search.pairWeight * log(1 + Double(n))))
        }
        return cost
    }

    /// The likeliest sentence for a whole reading, with its cost. Callers hold `lock`.
    private func bestPath(_ reading: String) -> Path? {
        let key = Array(reading)
        guard !key.isEmpty, key.count <= 64 else { return nil }
        var columns: [[Path]] = [[Path(cost: 0, text: "", last: "", rid: 0, words: [])]]
        for end in 1...key.count { columns.append(column(key, end: end, columns)) }
        return columns[key.count].min { (ending($0), $0.text) < (ending($1), $1.text) }
    }

    /// The search keeps paths while typing on; picks change their costs.
    private func forgetLattice() {
        lock.lock(); defer { lock.unlock() }
        latticeKey = []
        lattice = []
    }

    /// Words read exactly `reading`, cheapest first. Callers hold `lock`.
    private func exact(_ reading: String) -> [Word] {
        if let hit = exactCache[reading] { return hit }
        var words: [Word] = []
        query("SELECT cost, word, lid, rid FROM dict WHERE reading = ? ORDER BY cost LIMIT ?", [reading, Search.words]) { row in
            if let cost = row.int(0), let word = row.text(1), let lid = row.int(2), let rid = row.int(3) {
                words.append((cost, word, lid, rid))
            }
            return true
        }
        if exactCache.count > 20000 { exactCache.removeAll() }
        exactCache[reading] = words
        return words
    }

    /// How often each word follows `previous` in the corpus. Callers hold `lock`.
    private func followers(_ previous: String) -> [String: Int] {
        if let hit = followCache[previous] { return hit }
        var follow: [String: Int] = [:]
        if bigramTableExists {
            query("SELECT word, n FROM bigram WHERE prev = ?", [previous]) { row in
                if let word = row.text(0), !word.isEmpty, let n = row.int(1) { follow[word] = n }
                return true
            }
        }
        if followCache.count > 2000 { followCache.removeAll() }
        followCache[previous] = follow
        return follow
    }

    private lazy var bigramTableExists: Bool = {
        var found = false
        query("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'bigram'", []) { _ in
            found = true
            return false
        }
        return found
    }()

    // MARK: Learning

    /// Counts a picked candidate's words, each after the one before (`previous`
    /// first, "" at the start). Returns its last word, to continue from.
    @discardableResult
    func learn(_ words: [String], after previous: String = "") -> String? {
        guard LearnedWords.isEnabled, let last = words.last else { return nil }
        learned.record(Array(zip([previous] + words, words)).map { (previous: $0.0, word: $0.1) })
        forgetLattice()
        return last
    }

    // MARK: Typing slips

    struct Slip: Equatable {
        var typed: String
        var meant: String
        var corrected: String
        /// While typing: the letters the corrected sentence is typed with.
        var letters: String?
    }

    private static let keyRows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { Array($0) }
    private static let keyPlace: [Character: (row: Int, column: Int)] = {
        var place: [Character: (row: Int, column: Int)] = [:]
        for (row, keys) in keyRows.enumerated() {
            for (column, key) in keys.enumerated() { place[key] = (row, column) }
        }
        return place
    }()

    private static func neighbours(_ a: Character, _ b: Character) -> Bool {
        guard a != b, let p = keyPlace[a], let q = keyPlace[b] else { return false }
        return abs(p.row - q.row) <= 1 && abs(p.column - q.column) <= 1
    }

    /// A one-key slip in romaji being typed (watashiwa gakysei → がくせい): one
    /// letter swapped for a keyboard neighbour that turns into other kana and
    /// makes the sentence clearly likelier. Many searches: call off the main thread.
    func slip(letters raw: String) -> Slip? {
        let (pieces, pending) = Romaji.segments(raw)
        guard pending.isEmpty, pieces.count >= 3, pieces.count <= 24 else { return nil }
        let reading = pieces.map(\.kana).joined()
        guard reading.allSatisfy({ $0.isHiragana }) else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let typed = bestPath(reading) else { return nil }
        var best: (score: Int, slip: Slip)?
        for (index, piece) in pieces.enumerated() where piece.romaji.count <= 4 {
            let letters = Array(piece.romaji)
            for position in letters.indices {
                for other in "abcdefghijklmnopqrstuvwxyz" where Self.neighbours(letters[position], other) {
                    var changed = letters
                    changed[position] = other
                    var fixed = pieces.map(\.romaji)
                    fixed[index] = String(changed)
                    let fixedRaw = fixed.joined()
                    let (kana, rest) = Romaji.split(fixedRaw)
                    guard rest.isEmpty, kana != reading, kana.allSatisfy({ $0.isHiragana }),
                          let path = bestPath(kana) else { continue }
                    let score = ending(path) + Search.slipMargin
                    if score < ending(typed), score < (best?.score ?? .max) {
                        // Shown as kana: で → せ reads better than de → ce.
                        best = (score, Slip(typed: piece.kana, meant: Romaji.kana(String(changed)), corrected: path.text, letters: fixedRaw))
                    }
                }
            }
        }
        return best?.slip
    }

    /// A slip in written text: its reading typed one key off. Only where the text
    /// is what the reading converts to, so the fix changes nothing else.
    func slip(in sentence: String) -> Slip? {
        for run in sentence.split(whereSeparator: { !$0.isJapanese }).map(String.init) where run.count >= 3 {
            guard let reading = reading(run), reading.allSatisfy({ $0.isHiragana }) else { continue }
            let typed: String? = {
                lock.lock(); defer { lock.unlock() }
                return bestPath(reading)?.text
            }()
            guard typed == run, let found = slip(letters: Romaji.romaji(reading, typing: true)),
                  let range = sentence.range(of: run) else { continue }
            return Slip(typed: found.typed, meant: found.meant,
                        corrected: sentence.replacingCharacters(in: range, with: found.corrected), letters: nil)
        }
        return nil
    }

    // MARK: Written text

    /// Splits Japanese text into dictionary words, longest match first; a word
    /// in another form is found by its dictionary form (食べました → 食べる), with
    /// `surface` as written. Other characters are skipped.
    func segment(_ text: String, maxWord: Int = 10) -> [Entry] {
        let chars = Array(text)
        var index = 0, result: [Entry] = []
        lock.lock(); defer { lock.unlock() }
        while index < chars.count {
            guard chars[index].isJapanese else { index += 1; continue }
            var matched = false
            for length in stride(from: min(maxWord, chars.count - index), through: 1, by: -1) {
                let slice = chars[index..<index + length]
                guard slice.allSatisfy(\.isJapanese) else { continue }
                let surface = String(slice)
                if var entry = lockedEntry(surface) {
                    entry.surface = surface
                    result.append(entry)
                } else if let base = Deinflector.bases(surface).first(where: { lockedEntry($0.word) != nil }),
                          var entry = lockedEntry(base.word) {
                    entry.surface = surface
                    if let reading = entry.firstReading, let surfaceReading = base.reading(reading) {
                        entry.reading = surfaceReading
                    }
                    result.append(entry)
                } else {
                    continue
                }
                index += length
                matched = true
                break
            }
            if !matched { index += 1 }
        }
        return result
    }

    /// The words of a sentence as written, for comparing a rewrite word by word.
    func words(in text: String) -> [String] {
        let entries = segment(text)
        return entries.map(\.surface).joined() == text ? entries.map(\.surface) : text.map(String.init)
    }

    /// The kana reading of written Japanese, or nil where a word has none.
    func reading(_ text: String) -> String? {
        let entries = segment(text)
        guard entries.map(\.surface).joined() == text else { return nil }
        var out = ""
        for entry in entries {
            if entry.surface.allSatisfy({ $0.isHiragana || $0.isKatakana }) {
                out += Romaji.hiragana(entry.surface)
            } else if let reading = entry.surface == entry.word ? entry.firstReading : entry.reading {
                out += reading
            } else {
                return nil
            }
        }
        return out
    }

    /// The reading of running text, word by word, as the person likes it shown:
    /// "わたし は がくせい" or "watashi wa gakusei".
    func readingLine(_ text: String, style: ReadingStyle = KeyboardSettings.readingStyle) -> String {
        segment(text).compactMap { entry -> String? in
            let kana = entry.surface.allSatisfy({ $0.isHiragana || $0.isKatakana }) ? entry.surface
                : (entry.surface == entry.word ? entry.firstReading : entry.reading)
            return kana.map { style.show($0) }
        }.joined(separator: " ")
    }

    /// The reading of `entry` most used: the first listed (JMdict orders them).
    func commonReading(_ entry: Entry) -> String? { entry.firstReading }

    // MARK: Study data

    /// A word's JLPT level (5 = N5 … 1 = N1), its reading and an example sentence.
    struct JLPTWord: Equatable {
        var word: String
        var level: Int
        var reading: String
        var example: String?
        var exampleEnglish: String?

        /// Example translations exist in English only (the Tanaka Corpus).
        func exampleTranslation(_ language: GlossLanguage) -> String? { exampleEnglish }

        var levelName: String { "N\(level)" }
    }

    func jlpt(_ word: String) -> JLPTWord? {
        lock.lock(); defer { lock.unlock() }
        var result: JLPTWord?
        query("SELECT level, reading FROM jlpt WHERE word = ?", [word]) { row in
            result = JLPTWord(word: word, level: row.int(0) ?? 0, reading: row.text(1) ?? "")
            return false
        }
        if let example = lockedExample(word) {
            if result == nil, let entry = lockedEntry(word) {
                result = JLPTWord(word: word, level: 0, reading: entry.firstReading ?? "")
            }
            result?.example = example.ja
            result?.exampleEnglish = example.en
        }
        return result
    }

    /// An example sentence with the word, and its English.
    func example(_ word: String) -> (ja: String, en: String)? {
        lock.lock(); defer { lock.unlock() }
        return lockedExample(word)
    }

    private func lockedExample(_ word: String) -> (ja: String, en: String)? {
        var found: (ja: String, en: String)?
        query("SELECT ja, en FROM example WHERE word = ?", [word]) { row in
            if let ja = row.text(0) { found = (ja: ja, en: row.text(1) ?? "") }
            return false
        }
        return found
    }

    /// The dictionary entry, or one made from the JLPT list for the few JLPT words the dictionary lacks.
    func lookupEntry(_ word: String) -> Entry? {
        if let entry = entry(word) { return entry }
        guard let jlpt = jlpt(word) else { return nil }
        return Entry(word: word, surface: word, reading: jlpt.reading)
    }

    struct Kanji: Equatable {
        var kanji: String
        var strokes: Int?
        var grade: Int?
        var jlpt: Int?
        var onyomi: String
        var kunyomi: String
        var meanings: [String: String]

        func meaning(_ language: GlossLanguage) -> String? {
            let key = language == .portuguese ? "pt" : language.rawValue
            return meanings[key].flatMap { $0.isEmpty ? nil : $0 } ?? meanings["en"]
        }
    }

    func kanji(_ character: Character) -> Kanji? {
        lock.lock(); defer { lock.unlock() }
        var result: Kanji?
        query("SELECT strokes, grade, jlpt, onyomi, kunyomi, en, fr, es, pt FROM kanji WHERE kanji = ?", [String(character)]) { row in
            result = Kanji(kanji: String(character), strokes: row.int(0), grade: row.int(1), jlpt: row.int(2),
                           onyomi: row.text(3) ?? "", kunyomi: row.text(4) ?? "",
                           meanings: ["en": row.text(5) ?? "", "fr": row.text(6) ?? "", "es": row.text(7) ?? "", "pt": row.text(8) ?? ""])
            return false
        }
        return result
    }

    /// JLPT words that contain `text`, easiest first.
    func jlptWords(containing text: String, limit: Int = 6) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var words: [String] = []
        query("SELECT word FROM jlpt WHERE word LIKE ? AND word != ? ORDER BY level DESC, length(word) LIMIT ?",
              ["%" + text + "%", text, limit]) { row in
            if let word = row.text(0) { words.append(word) }
            return true
        }
        return words
    }

    /// JLPT words of a level (5 = N5), in the list's order.
    func jlptWords(level: Int, limit: Int = 2000) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var words: [String] = []
        query("SELECT word FROM jlpt WHERE level = ? LIMIT ?", [level, limit]) { row in
            if let word = row.text(0) { words.append(word) }
            return true
        }
        return words
    }

    /// Words that often come right after `word` (the `follow` table, most likely first).
    func following(_ word: String, limit: Int = 6) -> [String] {
        lock.lock(); defer { lock.unlock() }
        var words: [String] = []
        query("SELECT rest FROM follow WHERE head = ? ORDER BY rank LIMIT ?", [word, limit]) { row in
            if let rest = row.text(0), rest != Search.end, rest.allSatisfy(\.isJapanese) { words.append(rest) }
            return true
        }
        return words
    }

    /// Words for what is typed in the app's search: romaji ("taberu"), kana or
    /// Japanese text. Conversions of the whole reading first, then words that
    /// start with it, commonest first.
    func words(search typed: String, limit: Int = 30) -> [String] {
        let trimmed = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard !trimmed.isEmpty else { return [] }
        if trimmed.contains(where: \.isKanji) {
            return [trimmed] + jlptWords(containing: trimmed, limit: limit - 1)
        }
        let kana = trimmed.allSatisfy({ $0.isASCII }) ? Romaji.kana(trimmed.replacingOccurrences(of: " ", with: ""))
            : Romaji.hiragana(trimmed)
        guard kana.allSatisfy({ $0.isHiragana }), !kana.isEmpty, kana.count <= 24 else { return [] }
        var seen = Set<String>(), result: [String] = []
        for candidate in candidates(kana, limit: limit * 2) where candidate.consumed == kana.count {
            if seen.insert(candidate.text).inserted, entry(candidate.text) != nil { result.append(candidate.text) }
        }
        lock.lock()
        query("SELECT word FROM dict WHERE reading > ? AND reading < ? ORDER BY cost LIMIT ?", [kana, kana + "\u{FFFF}", limit * 3]) { row in
            if let word = row.text(0), seen.insert(word).inserted { result.append(word) }
            return result.count < limit * 2
        }
        lock.unlock()
        return Array(result.filter { entry($0) != nil }.prefix(limit))
    }

    // MARK: SQLite

    struct Row {
        let statement: OpaquePointer
        func text(_ column: Int32) -> String? {
            sqlite3_column_text(statement, column).map { String(cString: $0) }
        }
        func int(_ column: Int32) -> Int? {
            sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(statement, column))
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    /// Runs a cached statement; `row` returns false to stop early. Callers hold `lock`.
    private func query(_ sql: String, _ arguments: [Any], row: (Row) -> Bool) {
        guard let db else { return }
        var statement = statements[sql]
        if statement == nil {
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
            statements[sql] = statement
        }
        guard let statement else { return }
        defer { sqlite3_reset(statement); sqlite3_clear_bindings(statement) }
        for (offset, argument) in arguments.enumerated() {
            let index = Int32(offset + 1)
            if let value = argument as? String {
                sqlite3_bind_text(statement, index, value, -1, Self.transient)
            } else if let value = argument as? Int {
                sqlite3_bind_int64(statement, index, Int64(value))
            }
        }
        while sqlite3_step(statement) == SQLITE_ROW {
            if !row(Row(statement: statement)) { break }
        }
    }
}

/// Which language meanings, and the keyboard's own text, are shown in: the
/// phone's language unless the person picks one in the Nihongo app. The app and
/// the keyboard share the choice through the app group.
///
/// Vietnamese and English text is written at each call site (`text(_:_:)`); the
/// other languages come from Shared/Localizable.xcstrings, keyed by the English.
/// Word meanings come from JMdict in English, German, French, Spanish and
/// Russian; the other languages show the English meaning.
enum GlossLanguage: String, CaseIterable, Identifiable {
    case english = "en", vietnamese = "vi"
    case korean = "ko", chinese = "zh-Hans", thai = "th", indonesian = "id"
    case spanish = "es", french = "fr", german = "de", russian = "ru", portuguese = "pt-BR"

    static let appGroup = "group.com.banhtieu.nihongo"
    static let defaults = UserDefaults(suiteName: appGroup) ?? .standard

    var id: String { rawValue }

    /// Whether JMdict has meanings in this language; the others show English.
    var hasOwnMeanings: Bool { [.english, .german, .french, .spanish, .russian].contains(self) }

    /// "auto" or a rawValue. Kept in the shared keychain as well: without the App
    /// Group, which needs a signed-in Xcode, the app's defaults never reach the
    /// keyboard and it would fall back on the iPhone's language.
    static var setting: String {
        get { defaults.string(forKey: "meaningLanguage") ?? SharedKeychain.string("meaningLanguage") ?? "auto" }
        set {
            defaults.set(newValue, forKey: "meaningLanguage")
            SharedKeychain.set(newValue, for: "meaningLanguage")
        }
    }

    /// Copies a choice made before the keychain was used. Called by the app.
    static func publishSetting() { setting = setting }

    /// The language for a locale identifier such as "pt-PT", "zh-Hant-HK" or "vi-VN".
    init?(locale identifier: String) {
        let code = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? identifier
        switch code.lowercased() {
        case "en": self = .english
        case "vi": self = .vietnamese
        case "ko": self = .korean
        case "zh": self = .chinese
        case "th": self = .thai
        case "id", "in": self = .indonesian
        case "es": self = .spanish
        case "fr": self = .french
        case "de": self = .german
        case "ru": self = .russian
        case "pt": self = .portuguese
        default: return nil
        }
    }

    /// The first of the iPhone's preferred languages that Nihongo has, else English.
    static var device: GlossLanguage {
        Locale.preferredLanguages.lazy.compactMap { GlossLanguage(locale: $0) }.first ?? .english
    }

    static var current: GlossLanguage { GlossLanguage(rawValue: setting) ?? device }

    /// The app's own text: the language iOS picked for the app.
    static var interface: GlossLanguage {
        Bundle.main.preferredLocalizations.lazy.compactMap { GlossLanguage(locale: $0) }.first ?? device
    }

    /// Short tag on the keyboard: "EN", "VI", "PT"...
    var label: String { String(rawValue.prefix(2)).uppercased() }

    var name: String {
        switch self {
        case .english: return "English"
        case .vietnamese: return "Tiếng Việt"
        case .korean: return "한국어"
        case .chinese: return "简体中文"
        case .thai: return "ไทย"
        case .indonesian: return "Bahasa Indonesia"
        case .spanish: return "Español"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .russian: return "Русский"
        case .portuguese: return "Português (Brasil)"
        }
    }

    /// The name in English, for the instructions given to Apple's model.
    var englishName: String {
        switch self {
        case .english: return "English"
        case .vietnamese: return "Vietnamese"
        case .korean: return "Korean"
        case .chinese: return "Simplified Chinese"
        case .thai: return "Thai"
        case .indonesian: return "Indonesian"
        case .spanish: return "Spanish"
        case .french: return "French"
        case .german: return "German"
        case .russian: return "Russian"
        case .portuguese: return "Brazilian Portuguese"
        }
    }

    var flag: String {
        switch self {
        case .english: return "🇬🇧"
        case .vietnamese: return "🇻🇳"
        case .korean: return "🇰🇷"
        case .chinese: return "🇨🇳"
        case .thai: return "🇹🇭"
        case .indonesian: return "🇮🇩"
        case .spanish: return "🇪🇸"
        case .french: return "🇫🇷"
        case .german: return "🇩🇪"
        case .russian: return "🇷🇺"
        case .portuguese: return "🇧🇷"
        }
    }

    /// Text in this language. `vietnamese` and `english` may hold %1$@, %2$@...,
    /// filled from `arguments`; the English is the key in Localizable.xcstrings.
    func text(_ vietnamese: String, _ english: String, _ arguments: String...) -> String {
        let template: String
        switch self {
        case .vietnamese: template = vietnamese
        case .english: template = english
        default: template = Self.bundle(self)?.localizedString(forKey: english, value: english, table: nil) ?? english
        }
        var result = template
        for (offset, argument) in arguments.enumerated() {
            result = result.replacingOccurrences(of: "%\(offset + 1)$@", with: argument)
        }
        return result
    }

    /// Text for Apple's model: its instructions are written in Vietnamese and English only.
    func promptText(_ vietnamese: String, _ english: String) -> String {
        self == .vietnamese ? vietnamese : english
    }

    private static let bundleLock = NSLock()
    private static var bundles: [GlossLanguage: Bundle] = [:]

    /// The compiled catalog for one language: the app and the keyboard each
    /// carry Localizable.xcstrings, compiled into <language>.lproj.
    private static func bundle(_ language: GlossLanguage) -> Bundle? {
        bundleLock.lock(); defer { bundleLock.unlock() }
        if let hit = bundles[language] { return hit }
        let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
            ?? Bundle.main.path(forResource: String(language.rawValue.prefix(2)), ofType: "lproj")
        guard let path, let bundle = Bundle(path: path) else { return nil }
        bundles[language] = bundle
        return bundle
    }

    /// Whether text from a translator or model really is in this language: it
    /// may quote a Japanese word, but sometimes it answers in Japanese altogether.
    func accepts(_ text: String) -> Bool {
        var han = 0, letters = 0, kana = 0
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            if (0x3040...0x30FF).contains(scalar.value) { kana += 1; continue }
            if (0x3400...0x9FFF).contains(scalar.value) { han += 1 } else { letters += 1 }
        }
        // Chinese is written with hanzi alone: Japanese always has kana.
        if self == .chinese { return han > 0 && kana == 0 }
        return letters > 0 && (han + kana) * 3 <= letters
    }
}

/// The app's own text, in the language iOS picked for the app.
func Loc(_ vietnamese: String, _ english: String, _ arguments: String...) -> String {
    var result = GlossLanguage.interface.text(vietnamese, english)
    for (offset, argument) in arguments.enumerated() {
        result = result.replacingOccurrences(of: "%\(offset + 1)$@", with: argument)
    }
    return result
}

/// Small non-secret values shared by the app and the keyboard.
enum SharedKeychain {
    private static let group = "264RB56734.com.banhtieu.nihongo.shared"
    private static let service = "com.banhtieu.nihongo.settings"

    private static func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: key,
         kSecAttrAccessGroup: group]
    }

    static func string(_ key: String) -> String? {
        var request = query(key)
        request[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let update: [CFString: Any] = [kSecValueData: data]
        if SecItemUpdate(query(key) as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query(key)
            add[kSecValueData] = data
            add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
