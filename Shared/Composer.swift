import Foundation

/// Where composed text goes: the host text field in the keyboard extension,
/// or a local text view in the container app's playground.
protocol TextOutput: AnyObject {
    func insertText(_ text: String)
    func deleteBackward()
}

/// The word being typed. Romaji goes in, and its kana goes straight into the
/// document, rewriting only the part that changed (as Zhong's Composer did with
/// Pinyin): marked text was tried in Zhong and dropped, as hosts reflow the line
/// when it appears and disappears. Letters that may still become kana stay as
/// letters (kak → かk). Converting to kanji is the keyboard's job: it reads
/// `reading` and replaces the kana with a candidate through `finish(with:rest:)`.
///
/// Romaji conversion is a table lookup, far below a millisecond, so unlike
/// KeyIn's composer nothing runs on another thread.
final class Composer {
    weak var output: TextOutput?
    var onChange: (() -> Void)?

    /// The romaji typed so far.
    private(set) var raw = ""
    /// What this composition shows in the document: its kana, then pending letters.
    private(set) var preedit = ""
    private var lastKey = Date.distantPast

    static let allLetters: UInt32 = (1 << 26) - 1
    /// Letters that can follow `raw` (bit 0 = a), for enlarging likely keys.
    private(set) var nextLetters = allLetters

    var isComposing: Bool { !raw.isEmpty }

    /// The kana to convert: the finished kana, with a last lone n read as ん.
    var reading: String {
        let (kana, pending) = Romaji.split(raw)
        return pending == "n" ? kana + "ん" : kana
    }

    /// Letters at the end that are not kana yet, other than a last n.
    var pendingLetters: String {
        let pending = Romaji.split(raw).pending
        return pending == "n" ? "" : pending
    }

    func type(_ letter: String) {
        if raw.count >= 128 { commit() }
        raw += letter
        lastKey = Date()
        refresh()
    }

    /// Kana typed straight from the flick keys. The composition stays romaji
    /// underneath (letters that spell the kana back), so conversion, backspace and
    /// left-behind romaji work the same for both layouts. Letters still pending
    /// from QWERTY are dropped.
    func type(kana: String) {
        if raw.count >= 128 { commit() }
        spell(reading + kana)
    }

    /// The last kana of the composition, for the ゛゜小 key.
    var lastKana: Character? { isComposing ? reading.last : nil }

    /// Swaps the last kana (か → が, つ → っ): the ゛゜小 key.
    func replaceLastKana(with kana: String) {
        guard isComposing else { return }
        spell(String(reading.dropLast()) + kana)
    }

    private func spell(_ kana: String) {
        raw = Romaji.romaji(kana, typing: true)
        lastKey = Date()
        refresh()
    }

    func backspace() {
        guard !raw.isEmpty else {
            output?.deleteBackward()
            return
        }
        // A whole kana goes at once (きゃ is one key back), as on Apple's keyboard;
        // letters not yet kana go one by one.
        let (pieces, pending) = Romaji.segments(raw)
        if !pending.isEmpty {
            raw.removeLast()
        } else if let last = pieces.last {
            // The kana that should stay, and letters that give it back: dropping か
            // from kka must leave っ, which "k" alone no longer spells.
            let kept = last.kana.count > 1 ? String(last.kana.dropLast()) : ""
            let kana = pieces.dropLast().map(\.kana).joined() + kept
            let letters = String(raw.dropLast(last.romaji.count)) + (kept.isEmpty ? "" : Romaji.romaji(kept, typing: true))
            raw = Romaji.kana(letters) == kana ? letters : Romaji.romaji(kana, typing: true)
        }
        lastKey = Date()
        refresh()
    }

    /// Kept for the keyboard's call sites: the composition is always up to date.
    func settle() {}

    /// Keep what is shown (kana) and forget the composition: return, punctuation,
    /// a cursor move or dismissal. A lone last n becomes ん.
    func commit() {
        guard !raw.isEmpty else { return }
        let (kana, pending) = Romaji.split(raw)
        finish(with: kana + (pending == "n" ? "ん" : pending), rest: "")
    }

    /// Replaces the composition with `text` and goes on composing `rest`
    /// (romaji): a candidate that covered only the start of the reading.
    func finish(with text: String, rest: String) {
        show(text)
        shown = ""
        raw = ""
        preedit = ""
        nextLetters = Self.allLetters
        if rest.isEmpty {
            onChange?()
        } else {
            raw = rest
            refresh()
        }
    }

    /// Whether the text before the cursor can still be ours. Hosts report our own
    /// edits late and some report no context at all, so while the typist is
    /// active, or when the host says nothing, the composition is kept: wrongly
    /// ending it would lose the letters in flight.
    func owns(textBefore: String?) -> Bool {
        guard !shown.isEmpty, Date().timeIntervalSince(lastKey) > 1,
              let textBefore, !textBefore.isEmpty else { return true }
        return textBefore.hasSuffix(shown)
    }

    /// Host text changed underneath us; the shown kana is no longer ours to replace.
    func reset() {
        raw = ""; shown = ""; preedit = ""
        nextLetters = Self.allLetters
        onChange?()
    }

    // MARK: Document

    /// What this composition has typed into the document so far.
    private var shown = ""

    private func refresh() {
        preedit = Romaji.kana(raw)
        nextLetters = raw.isEmpty ? Self.allLetters : Romaji.nextLetters(raw)
        show(raw.isEmpty ? "" : preedit)
        onChange?()
    }

    /// Replace the previously shown text with `text`, touching only the differing suffix.
    private func show(_ text: String) {
        let common = zip(shown, text).prefix { $0 == $1 }.count
        for _ in 0..<(shown.count - common) { output?.deleteBackward() }
        let suffix = String(text.dropFirst(common))
        if !suffix.isEmpty { output?.insertText(suffix) }
        shown = text
    }
}
