import Foundation
import SQLite3

/// What the person picked from the conversion candidates: how often each word followed
/// the word before it ("" at the start of a reading). Counts only, never sentences,
/// kept in a small SQLite file on the device (the App Group's, else the keyboard's own)
/// and mixed into the sentence search by NihongoDictionary.bonus (tools/engine.py
/// learning). The app can switch learning off and ask for everything to be forgotten.
final class LearnedWords {
    static let shared = LearnedWords()

    /// Rows kept at most; the least picked, least recently used go first.
    static let limit = 20_000
    private static let settingKey = "learnPicks"
    private static let resetKey = "learnedResetAt"

    private var db: OpaquePointer?
    private let lock = NSLock()
    private let queue = DispatchQueue(label: "nihongo.learned")
    private var picks: [String: [String: Int]] = [:]
    private var writes = 0
    private let directory: URL?

    /// `directory` is for tests; nil finds the shared or the extension's own folder.
    init(directory: URL? = nil) {
        self.directory = directory ?? Self.folder()
        open()
    }

    /// Picks after `previous`, word -> count. Callers may hold NihongoDictionary's lock.
    func after(_ previous: String) -> [String: Int]? {
        lock.lock(); defer { lock.unlock() }
        return picks[previous]
    }

    var isEmpty: Bool {
        lock.lock(); defer { lock.unlock() }
        return picks.isEmpty
    }

    /// Learning is on unless switched off in the app.
    static var isEnabled: Bool {
        get { (GlossLanguage.defaults.string(forKey: settingKey) ?? SharedKeychain.string(settingKey)) != "off" }
        set {
            GlossLanguage.defaults.set(newValue ? "on" : "off", forKey: settingKey)
            SharedKeychain.set(newValue ? "on" : "off", for: settingKey)
        }
    }

    /// Counts one pick of each pair, in order.
    func record(_ pairs: [(previous: String, word: String)]) {
        guard !pairs.isEmpty, Self.isEnabled else { return }
        lock.lock()
        for pair in pairs { picks[pair.previous, default: [:]][pair.word, default: 0] += 1 }
        lock.unlock()
        let day = Int(Date().timeIntervalSince1970 / 86_400)
        queue.async { [self] in
            guard db != nil else { return }
            exec("BEGIN")
            for pair in pairs {
                run("INSERT INTO picks VALUES (?, ?, 1, ?) ON CONFLICT(prev, word) DO UPDATE SET n = n + 1, used = ?",
                    [pair.previous, pair.word, day, day])
            }
            exec("COMMIT")
            writes += pairs.count
            if writes >= 200 { writes = 0; prune() }
        }
    }

    /// Waits until every pick so far is on disk.
    func flush() { queue.sync {} }

    /// Forgets everything here, now.
    func forget() {
        lock.lock(); picks = [:]; lock.unlock()
        queue.sync { exec("DELETE FROM picks") }
    }

    /// The app asks the keyboard to forget: the keyboard may keep its own file the
    /// app cannot reach, so the request goes through the shared settings as well.
    static func requestForget() {
        let stamp = String(Int(Date().timeIntervalSince1970 * 1000))
        GlossLanguage.defaults.set(stamp, forKey: resetKey)
        SharedKeychain.set(stamp, for: resetKey)
        shared.forget()
        UserDefaults.standard.set(stamp, forKey: resetKey)
    }

    /// Called when the keyboard appears: honours a request to forget made in the app.
    func applyRequests() {
        let stamp = GlossLanguage.defaults.string(forKey: Self.resetKey) ?? SharedKeychain.string(Self.resetKey)
        guard let stamp, stamp != UserDefaults.standard.string(forKey: Self.resetKey) else { return }
        forget()
        UserDefaults.standard.set(stamp, forKey: Self.resetKey)
    }

    // MARK: Storage

    private static func folder() -> URL? {
        let manager = FileManager.default
        if let group = manager.containerURL(forSecurityApplicationGroupIdentifier: GlossLanguage.appGroup) {
            let url = group.appendingPathComponent("Library/Application Support", isDirectory: true)
            if (try? manager.createDirectory(at: url, withIntermediateDirectories: true)) != nil,
               manager.isWritableFile(atPath: url.path) { return url }
        }
        guard let own = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        try? manager.createDirectory(at: own, withIntermediateDirectories: true)
        return own
    }

    private func open() {
        guard let directory else { return }
        let url = directory.appendingPathComponent("learned.sqlite")
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK
        else { db = nil; return }
        // Readable only while the iPhone is unlocked after the first unlock, like the keychain items.
        try? (url as NSURL).setResourceValue(URLFileProtection.completeUntilFirstUserAuthentication, forKey: .fileProtectionKey)
        exec("CREATE TABLE IF NOT EXISTS picks(prev TEXT, word TEXT, n INTEGER, used INTEGER, PRIMARY KEY(prev, word)) WITHOUT ROWID")
        var loaded: [String: [String: Int]] = [:]
        select("SELECT prev, word, n FROM picks") { statement in
            if let previous = sqlite3_column_text(statement, 0), let word = sqlite3_column_text(statement, 1) {
                loaded[String(cString: previous), default: [:]][String(cString: word)] = Int(sqlite3_column_int64(statement, 2))
            }
        }
        picks = loaded
    }

    /// Keeps the file small: drops the least picked, least recently used rows. On `queue`.
    private func prune() {
        var count = 0
        select("SELECT count(*) FROM picks") { count = Int(sqlite3_column_int64($0, 0)) }
        guard count > Self.limit else { return }
        let drop = count - Self.limit * 4 / 5
        var dropped: [(String, String)] = []
        select("SELECT prev, word FROM picks ORDER BY n, used LIMIT \(drop)") { statement in
            if let previous = sqlite3_column_text(statement, 0), let word = sqlite3_column_text(statement, 1) {
                dropped.append((String(cString: previous), String(cString: word)))
            }
        }
        exec("BEGIN")
        for (previous, word) in dropped { run("DELETE FROM picks WHERE prev = ? AND word = ?", [previous, word]) }
        exec("COMMIT")
        lock.lock()
        for (previous, word) in dropped {
            picks[previous]?[word] = nil
            if picks[previous]?.isEmpty == true { picks[previous] = nil }
        }
        lock.unlock()
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func exec(_ sql: String) {
        guard let db else { return }
        sqlite3_exec(db, sql, nil, nil, nil)
    }

    private func run(_ sql: String, _ arguments: [Any]) {
        guard let db else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(statement) }
        for (offset, argument) in arguments.enumerated() {
            let index = Int32(offset + 1)
            if let value = argument as? String {
                sqlite3_bind_text(statement, index, value, -1, Self.transient)
            } else if let value = argument as? Int {
                sqlite3_bind_int64(statement, index, Int64(value))
            }
        }
        sqlite3_step(statement)
    }

    private func select(_ sql: String, row: (OpaquePointer) -> Void) {
        guard let db else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return }
        defer { sqlite3_finalize(statement) }
        while sqlite3_step(statement) == SQLITE_ROW { row(statement) }
    }
}
