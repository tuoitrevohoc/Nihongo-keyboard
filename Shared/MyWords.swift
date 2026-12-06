import Combine
import Foundation

/// The words a person chose to keep: added from the app's dictionary or with the
/// ☆ on the keyboard's lookup card. Nothing is added on its own. The list lives
/// in the shared keychain, which the keyboard can write without Full Access, and
/// is mirrored in the app group.
final class MyWords: ObservableObject {
    static let shared = MyWords()

    private static let key = "myWords"
    static let limit = 2000

    /// Newest first.
    @Published private(set) var words: [String] = []

    init() { reload() }

    /// Picks up words the keyboard added since.
    func reload() {
        let stored = SharedKeychain.string(Self.key) ?? GlossLanguage.defaults.string(forKey: Self.key) ?? ""
        let list = stored.split(separator: "\n").map(String.init)
        if list != words { words = list }
    }

    func contains(_ word: String) -> Bool { words.contains(word) }

    /// Adds the word, or takes it out if it is there. Returns whether it is kept now.
    @discardableResult
    func toggle(_ word: String) -> Bool {
        reload()
        if contains(word) { remove(word); return false }
        words.insert(word, at: 0)
        if words.count > Self.limit { words.removeLast(words.count - Self.limit) }
        save()
        return true
    }

    func remove(_ word: String) {
        words.removeAll { $0 == word }
        save()
    }

    private func save() {
        let joined = words.joined(separator: "\n")
        SharedKeychain.set(joined, for: Self.key)
        GlossLanguage.defaults.set(joined, forKey: Self.key)
    }
}

/// Words looked up in the app, newest first. The app's own; the keyboard keeps none.
enum LookupHistory {
    private static let key = "lookupHistory"
    static let limit = 30

    static var words: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    static func add(_ word: String) {
        var list = words.filter { $0 != word }
        list.insert(word, at: 0)
        UserDefaults.standard.set(Array(list.prefix(limit)), forKey: key)
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}
