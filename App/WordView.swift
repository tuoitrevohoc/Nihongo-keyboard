import SwiftUI

/// One word: reading and pitch accent, meaning, JLPT level, an example, its kanji
/// and the words that often follow it. Opened from the dictionary and from other words.
struct WordView: View {
    let word: String
    @ObservedObject private var myWords = MyWords.shared
    @State private var language = GlossLanguage.current

    private var dictionary: NihongoDictionary { .shared }
    private var entry: NihongoDictionary.Entry? { dictionary.lookupEntry(word) }
    private var jlpt: NihongoDictionary.JLPTWord? { dictionary.jlpt(word) }

    var body: some View {
        let entry = entry, jlpt = jlpt
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(entry, jlpt)
                if let jlpt, let example = jlpt.example {
                    section(Loc("Ví dụ", "Example")) {
                        Card { SentenceBlock(text: example, translation: jlpt.exampleTranslation(language)) }
                    }
                }
                kanji
                related
            }
            .padding(16)
        }
        .background(Brand.screen.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    myWords.toggle(word)
                } label: {
                    Label(myWords.contains(word) ? Loc("Đã lưu", "Saved") : Loc("Lưu", "Save"),
                          systemImage: myWords.contains(word) ? "star.fill" : "star")
                }
            }
        }
        .onAppear {
            language = GlossLanguage.current
            myWords.reload()
            LookupHistory.add(word)
        }
    }

    private func header(_ entry: NihongoDictionary.Entry?, _ jlpt: NihongoDictionary.JLPTWord?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(word).font(.system(size: word.count > 3 ? 48 : 64, weight: .semibold)).textSelection(.enabled)
            HStack(spacing: 10) {
                Text(entry.map { NihongoKeyboardView.readingText($0, style: KeyboardSettings.readingStyle) }
                     ?? jlpt.map { KeyboardSettings.readingStyle.show($0.reading) } ?? "")
                    .font(.title3).foregroundStyle(Brand.red)
                SpeakButton(text: word)
            }
            if let meaning = entry?.meaning(language) {
                Text(meaning).font(.title3).fixedSize(horizontal: false, vertical: true)
            }
            if let jlpt, jlpt.level > 0 {
                HStack(spacing: 6) {
                    Tag(text: "JLPT " + jlpt.levelName, strong: true)
                    if !language.hasOwnMeanings, language != .english {
                        Tag(text: Loc("nghĩa tiếng Anh", "English meaning"))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Each kanji of the word, or, for a single kanji, its readings and the words built on it.
    @ViewBuilder private var kanji: some View {
        let chars = Array(word.filter(\.isKanji))
        if word.count == 1, let char = chars.first, let info = dictionary.kanji(char) {
            section(Loc("Chữ Kanji", "Kanji")) { Card { KanjiFacts(kanji: info, language: language) } }
            let words = dictionary.jlptWords(containing: word, limit: 10)
            if !words.isEmpty {
                section(Loc("Từ có chữ này", "Words with this kanji")) { WordChips(words: words) }
            }
        } else if !chars.isEmpty {
            section(Loc("Từng chữ Kanji", "Kanji")) {
                Card {
                    ForEach(Array(chars.enumerated()), id: \.offset) { _, char in
                        NavigationLink { WordView(word: String(char)) } label: { KanjiRow(char: char, language: language) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var related: some View {
        let next = dictionary.following(word, limit: 6)
        if !next.isEmpty {
            section(Loc("Hay đi cùng", "Often followed by")) { WordChips(words: next.map { word + $0 }, linkTo: next) }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }
}

/// A Japanese sentence with its reading, a speaker and a translation.
struct SentenceBlock: View {
    var text: String
    var reading: String?
    var translation: String?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(text).font(.title3).textSelection(.enabled)
                Text(reading ?? NihongoDictionary.shared.readingLine(text))
                    .font(.footnote).foregroundStyle(Brand.red)
                if let translation { Text(translation).font(.subheadline).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            SpeakButton(text: text)
        }
    }
}

struct SpeakButton: View {
    var text: String
    @State private var failed = false

    var body: some View {
        Button {
            Pronouncer.shared.speak(text) { ok in DispatchQueue.main.async { failed = !ok } }
        } label: {
            Image(systemName: failed ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.body.weight(.medium)).foregroundStyle(Brand.red)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Loc("Phát âm", "Pronounce"))
    }
}

/// A kanji's readings, strokes, levels and meaning.
struct KanjiFacts: View {
    var kanji: NihongoDictionary.Kanji
    var language: GlossLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !kanji.onyomi.isEmpty { fact(Loc("Âm On", "On reading"), kanji.onyomi) }
            if !kanji.kunyomi.isEmpty { fact(Loc("Âm Kun", "Kun reading"), kanji.kunyomi) }
            if let meaning = kanji.meaning(language) { fact(Loc("Nghĩa", "Meaning"), meaning) }
            HStack(spacing: 6) {
                if let strokes = kanji.strokes { Tag(text: Loc("%1$@ nét", "%1$@ strokes", "\(strokes)")) }
                if let level = kanji.jlpt { Tag(text: "JLPT N\(level)", strong: true) }
                if let grade = kanji.grade { Tag(text: grade <= 6 ? Loc("Lớp %1$@", "Grade %1$@", "\(grade)") : Loc("Jōyō", "Jōyō")) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.body).textSelection(.enabled)
        }
    }
}

struct Tag: View {
    var text: String
    var strong = false

    var body: some View {
        Text(text).font(.caption.weight(.semibold))
            .foregroundStyle(strong ? Color.white : Color.secondary)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(strong ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Brand.card), in: Capsule())
    }
}

private struct KanjiRow: View {
    var char: Character
    var language: GlossLanguage

    var body: some View {
        let info = NihongoDictionary.shared.kanji(char)
        HStack(spacing: 14) {
            Text(String(char)).font(.system(size: 30, weight: .medium))
            VStack(alignment: .leading, spacing: 2) {
                Text([info?.onyomi, info?.kunyomi].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Brand.red).lineLimit(1)
                Text(info?.meaning(language) ?? "").font(.subheadline).foregroundStyle(.primary).lineLimit(2)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }
}

/// Tappable words in a wrapping row; `linkTo` opens other words than the ones shown.
struct WordChips: View {
    var words: [String]
    var linkTo: [String]?

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                NavigationLink { WordView(word: linkTo?[index] ?? word) } label: {
                    Text(word).font(.body).foregroundStyle(.primary)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Brand.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Lays views out in rows, wrapping to the next row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [], row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !row.items.isEmpty, row.width + spacing + size.width > width {
                rows.append(row); row = Row()
            }
            row.width += (row.items.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
