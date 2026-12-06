import SwiftUI

/// JLPT grammar points (data/jlpt/jlpt-grammar.json, written in tools/make_grammar.py with the
/// keyboard's rules). Text is in English and Vietnamese; other languages show the English.
final class GrammarLibrary {
    struct Point: Identifiable, Decodable {
        struct Example: Decodable { var ja: String }
        struct Text: Decodable {
            var title: String
            var category: String
            var explanation: String
            var examples: [String]
        }

        var id: String
        var level: Int
        var structure: String
        var examples: [Example]
        var text: [String: Text]

        func text(_ language: GlossLanguage) -> Text? { text[language.rawValue] ?? text["en"] }

        func title(_ language: GlossLanguage) -> String { text(language)?.title ?? structure }

        /// Lower-cased text to search in, in every language it has.
        fileprivate var haystack: String {
            ([structure] + examples.map(\.ja) + text.values.flatMap { [$0.title, $0.category] })
                .joined(separator: "\n").lowercased()
        }

        /// The title and structure only, for matching a point found in a sentence.
        fileprivate var heading: String {
            ([structure] + text.values.map(\.title)).joined(separator: "\n").lowercased()
        }
    }

    static let shared = GrammarLibrary()
    /// N5 (the first) to N1.
    static let levels = [5, 4, 3, 2, 1]

    let points: [Point]
    private let haystacks: [String]
    private let headings: [String]

    init(url: URL? = Bundle.main.url(forResource: "jlpt-grammar", withExtension: "json")) {
        let data = url.flatMap { try? Data(contentsOf: $0) }
        points = data.flatMap { try? JSONDecoder().decode([Point].self, from: $0) } ?? []
        haystacks = points.map(\.haystack)
        headings = points.map(\.heading)
    }

    func points(level: Int) -> [Point] { points.filter { $0.level == level } }

    /// Points whose title, structure, category or examples contain every word of `query`.
    /// `headingsOnly` looks in titles and structures alone.
    func search(_ query: String, headingsOnly: Bool = false) -> [Point] {
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !terms.isEmpty else { return [] }
        return zip(points, headingsOnly ? headings : haystacks)
            .filter { _, hay in terms.allSatisfy(hay.contains) }.map(\.0)
    }

    /// The Japanese in a grammar point's title, as search terms: "〜ている: ongoing" -> "ている",
    /// "〜より〜のほうが" -> "より のほうが".
    static func japaneseTerms(_ title: String) -> String? {
        let runs = title.split { !($0.isHiragana || $0.isKatakana || $0.isKanji) }.map(String.init)
        return runs.isEmpty ? nil : runs.joined(separator: " ")
    }

    static func levelName(_ level: Int) -> String { "JLPT N\(level)" }
}

struct GrammarPointRow: View {
    var point: GrammarLibrary.Point
    var language: GlossLanguage
    var showLevel = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(point.title(language)).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                Text(point.structure).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 0)
            if showLevel { Text(GrammarLibrary.levelName(point.level)).font(.caption).foregroundStyle(.secondary) }
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct GrammarPointView: View {
    var point: GrammarLibrary.Point
    @State private var language = GlossLanguage.current

    var body: some View {
        let text = point.text(language)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(point.title(language)).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Tag(text: GrammarLibrary.levelName(point.level), strong: true)
                        if let category = text?.category, !category.isEmpty { Tag(text: category) }
                    }
                }
                section(Loc("Cấu trúc", "Structure")) {
                    Card { Text(point.structure).font(.title3.weight(.medium)).textSelection(.enabled) }
                }
                if let explanation = text?.explanation, !explanation.isEmpty {
                    section(Loc("Giải thích", "Explanation")) {
                        Card { Text(explanation).font(.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                    }
                }
                if !point.examples.isEmpty {
                    section(Loc("Ví dụ", "Examples")) {
                        Card {
                            ForEach(Array(point.examples.enumerated()), id: \.offset) { index, example in
                                SentenceBlock(text: example.ja,
                                              translation: text.flatMap { index < $0.examples.count ? $0.examples[index] : nil })
                                if index < point.examples.count - 1 { Divider() }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(Brand.screen.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { language = GlossLanguage.current }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }
}

/// Library points that go with a grammar point found in a sentence (matched on its Japanese).
struct RelatedGrammarView: View {
    var title: String
    var query: String
    @State private var language = GlossLanguage.current

    var body: some View {
        let points = GrammarLibrary.shared.search(query, headingsOnly: true)
        ScrollView {
            Card {
                if points.isEmpty {
                    Text(Loc("Chưa có trong thư viện.", "Not in the library yet.")).foregroundStyle(.secondary)
                }
                ForEach(points) { point in
                    NavigationLink { GrammarPointView(point: point) } label: {
                        GrammarPointRow(point: point, language: language, showLevel: true)
                    }
                    .buttonStyle(.plain)
                    if point.id != points.last?.id { Divider() }
                }
            }
            .padding(16)
        }
        .background(Brand.screen.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
