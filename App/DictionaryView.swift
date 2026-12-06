import SwiftUI

/// Look words up by Japanese, romaji, kana or handwriting; keep the ones worth keeping.
struct DictionaryView: View {
    @ObservedObject private var myWords = MyWords.shared
    @State private var query = ""
    @State private var language = GlossLanguage.current
    @State private var history: [String] = []
    @State private var writing = false

    private static let examples = ["こんにちは", "勉強", "ありがとう", "日本", "友達", "仕事"]

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    /// Text with kanji is split into words (in their dictionary forms); kana
    /// and romaji are read as a reading.
    private var results: [String] {
        let text = trimmed
        guard !text.isEmpty else { return [] }
        let dictionary = NihongoDictionary.shared
        if text.contains(where: \.isKanji) {
            var words = dictionary.lookupEntry(text) != nil ? [text] : []
            words += dictionary.segment(text).map(\.word).filter { $0 != text }
            words += dictionary.jlptWords(containing: text, limit: 10)
            var seen = Set<String>()
            return words.filter { seen.insert($0).inserted }
        }
        return dictionary.words(search: text)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if trimmed.isEmpty {
                        home
                    } else if results.isEmpty {
                        Text(Loc("Không tìm thấy từ này.", "No results for this word."))
                            .foregroundStyle(.secondary).padding(.top, 24).frame(maxWidth: .infinity)
                    } else {
                        Card {
                            ForEach(results, id: \.self) { word in
                                NavigationLink { WordView(word: word) } label: { WordRow(word: word, language: language) }
                                    .buttonStyle(.plain)
                                if word != results.last { Divider() }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Brand.screen.ignoresSafeArea())
            .navigationTitle(Loc("Từ điển", "Dictionary"))
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: Loc("Tiếng Nhật hoặc romaji", "Japanese or romaji"))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { writing = true } label: {
                        Label(Loc("Viết tay", "Handwriting"), systemImage: "hand.draw")
                    }
                }
            }
            .sheet(isPresented: $writing) {
                HandwritingSheet { query += $0 }
                    .presentationDetents([.medium])
            }
            .onAppear {
                language = GlossLanguage.current
                myWords.reload()
                history = LookupHistory.words
            }
        }
    }

    @ViewBuilder private var home: some View {
        if myWords.words.isEmpty && history.isEmpty {
            DictionaryArt()
            Text(Loc("Thử tra", "Try looking up")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(Self.examples, id: \.self) { word in
                    NavigationLink { WordView(word: word) } label: {
                        Text(word).font(.title3.weight(.medium)).foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .background(Brand.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            Text(Loc("Bấm ☆ ở một từ, trong app hay trong thẻ tra nghĩa của bàn phím, để lưu vào Từ của tôi.",
                     "Tap ☆ on a word, here or on the keyboard's lookup card, to keep it in My words."))
                .font(.footnote).foregroundStyle(.secondary)
        }
        if !myWords.words.isEmpty {
            heading(Loc("Từ của tôi", "My words") + " · \(myWords.words.count)")
            Card {
                ForEach(myWords.words, id: \.self) { word in
                    HStack {
                        NavigationLink { WordView(word: word) } label: { WordRow(word: word, language: language) }
                            .buttonStyle(.plain)
                        Button { withAnimation { myWords.remove(word) } } label: {
                            Image(systemName: "star.fill").foregroundStyle(Brand.red)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Loc("Bỏ khỏi Từ của tôi", "Remove from My words"))
                    }
                    if word != myWords.words.last { Divider() }
                }
            }
        }
        if !history.isEmpty {
            HStack {
                heading(Loc("Vừa tra", "Recent"))
                Spacer()
                Button(Loc("Xoá", "Clear")) { LookupHistory.clear(); history = [] }.font(.subheadline)
            }
            WordChips(words: history)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
    }
}

/// A word, its reading, a short meaning and its JLPT level.
struct WordRow: View {
    var word: String
    var language: GlossLanguage

    var body: some View {
        let dictionary = NihongoDictionary.shared
        let entry = dictionary.lookupEntry(word)
        let jlpt = dictionary.jlpt(word)
        let style = KeyboardSettings.readingStyle
        HStack(spacing: 14) {
            Text(word).font(.system(size: 26, weight: .medium)).lineLimit(1).fixedSize()
            VStack(alignment: .leading, spacing: 2) {
                Text((entry.flatMap(dictionary.commonReading) ?? jlpt?.reading).map(style.show) ?? "").font(.footnote).foregroundStyle(Brand.red)
                Text(entry?.brief(language) ?? "").font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 0)
            if let jlpt, jlpt.level > 0 { Text(jlpt.levelName).font(.caption).foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// Write a character with a finger; each pick is added to the search.
struct HandwritingSheet: View {
    var pick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var strokes: [[CGPoint]] = []
    @State private var canvas = HandwritingCanvasBox()

    private var candidates: [String] {
        strokes.isEmpty ? [] : HandwritingRecognizer.shared.recognize(strokes, limit: 10)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button(Loc("Xoá", "Clear")) { canvas.view.clear() }
                Spacer()
                Text(Loc("Viết một chữ", "Write a character")).font(.headline)
                Spacer()
                Button(Loc("Xong", "Done")) { dismiss() }.font(.headline)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(candidates, id: \.self) { char in
                        Button {
                            pick(char)
                            canvas.view.clear()
                        } label: {
                            Text(char).font(.title2).foregroundStyle(.primary).frame(minWidth: 48, minHeight: 48)
                                .background(Brand.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
            .frame(height: 52)
            CanvasView(box: canvas) { strokes = $0 }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: 320)
        }
        .padding(16)
    }
}

/// Keeps the one UIKit canvas across SwiftUI updates.
final class HandwritingCanvasBox {
    let view = HandwritingCanvas(frame: .zero)
}

private struct CanvasView: UIViewRepresentable {
    var box: HandwritingCanvasBox
    var changed: ([[CGPoint]]) -> Void

    func makeUIView(context: Context) -> HandwritingCanvas {
        box.view.onStrokesChanged = changed
        return box.view
    }

    func updateUIView(_ view: HandwritingCanvas, context: Context) {
        view.onStrokesChanged = changed
    }
}
