import Foundation

/// Translates candidates for the candidate list with Apple's on-device
/// Translation (through SentenceTranslator, sharing its cache and sessions),
/// one at a time, in the order the rows came on screen. A candidate that fails
/// keeps its dictionary meanings. Nothing is logged.
@MainActor
final class CandidateTranslator {
    static let shared = CandidateTranslator()

    /// Called with each sentence that now has a translation.
    var onTranslated: ((String) -> Void)?

    private var cache: [String: String] = [:]
    private var queue: [(text: String, language: GlossLanguage)] = []
    private var tried = Set<String>()
    private var running: String?
    /// A stalled model must not hold up the rows after it.
    private static let patience: TimeInterval = 8

    var isAvailable: Bool { NihongoPro.isActive }

    private func key(_ text: String, _ language: GlossLanguage) -> String { language.rawValue + "\n" + text }

    func cached(_ text: String, _ language: GlossLanguage) -> String? {
        cache[key(text, language)] ?? SentenceTranslator.shared.cached(text, language)
    }

    func request(_ text: String, _ language: GlossLanguage) {
        guard isAvailable, cached(text, language) == nil, tried.insert(key(text, language)).inserted else { return }
        queue.append((text, language))
        runNext()
    }

    /// The list changed or closed: what was waiting may be tried again later.
    func clearQueue() {
        for item in queue { tried.remove(key(item.text, item.language)) }
        queue.removeAll()
    }

    private func runNext() {
        guard running == nil, !queue.isEmpty else { return }
        let item = queue.removeFirst()
        let key = key(item.text, item.language)
        running = key
        Task { @MainActor [weak self] in
            let translation = await Self.ask(item.text, item.language)
            guard let self else { return }
            if let translation {
                if self.cache.count > 300 { self.cache.removeAll() }
                self.cache[key] = translation
                self.onTranslated?(item.text)
            }
            self.finished(key)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience) { [weak self] in self?.finished(key) }
    }

    private func finished(_ key: String) {
        guard running == key else { return }
        running = nil
        runNext()
    }

    private static func ask(_ text: String, _ language: GlossLanguage) async -> String? {
        await SentenceTranslator.shared.translateNow(text, to: language)
    }
}
