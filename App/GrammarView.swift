import SwiftUI

/// Check a sentence, then browse the JLPT grammar points by level.
struct GrammarView: View {
    @EnvironmentObject private var store: ProStore
    @State private var sentence = ""
    @State private var language = GlossLanguage.current
    @State private var suggestion: NaturalPhrasing.Suggestion?
    @State private var naturalMessage: String?
    @State private var thinking = false
    @State private var showPlans = false
    /// Translations of the suggested sentences, in the meaning language.
    @State private var translations: [String: String] = [:]
    /// A one-key romaji slip in `sentence`, looked for in the background.
    @State private var slip: NihongoDictionary.Slip?
    @State private var slipFor: String?
    @State private var search = ""
    @AppStorage("jlptGrammarLevel") private var level = 5
    @FocusState private var editing: Bool

    private var library: GrammarLibrary { .shared }
    private var hasSentence: Bool { sentence.contains(where: \.isJapanese) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if search.isEmpty {
                        checker
                        if hasSentence {
                            review
                            section(Loc("Cách nói tự nhiên", "Natural phrasing")) { natural }
                        }
                        levels
                        pointList(library.points(level: level), showLevel: false)
                    } else {
                        let found = library.search(search)
                        if found.isEmpty {
                            Text(Loc("Không tìm thấy điểm ngữ pháp nào.", "No grammar points found."))
                                .foregroundStyle(.secondary).padding(.top, 24).frame(maxWidth: .infinity)
                        } else {
                            pointList(found, showLevel: true)
                        }
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Brand.screen.ignoresSafeArea())
            .navigationTitle(Loc("Ngữ pháp", "Grammar"))
            .searchable(text: $search, prompt: Loc("Tìm điểm ngữ pháp", "Search grammar points"))
            .onAppear { language = GlossLanguage.current }
            .task(id: sentence) {
                let typed = sentence
                guard typed.contains(where: \.isJapanese) else { slip = nil; slipFor = typed; return }
                let found = await Task.detached(priority: .userInitiated) { NihongoDictionary.shared.slip(in: typed) }.value
                guard !Task.isCancelled else { return }
                slip = found
                slipFor = typed
            }
            .sheet(isPresented: $showPlans) { PlansView() }
        }
    }

    // MARK: Checker

    private var checker: some View {
        section(Loc("Kiểm tra câu", "Check a sentence")) {
            Card {
                TextField(Loc("Gõ một câu tiếng Nhật", "Type a Japanese sentence"),
                          text: $sentence, axis: .vertical)
                    .font(.title3)
                    .lineLimit(1...6)
                    .focused($editing)
                    .onChange(of: sentence) { _ in if sentence != suggestion?.sentence { suggestion = nil }; naturalMessage = nil }
                if !sentence.isEmpty {
                    HStack {
                        Spacer()
                        Button(Loc("Xoá", "Clear")) { sentence = ""; editing = false }
                    }
                }
            }
        }
    }

    @ViewBuilder private var review: some View {
        section(Loc("Nhận xét", "Review")) {
            if let slip, slipFor == sentence {
                Card {
                    Text(Loc("Có thể gõ nhầm: ", "Possible typo: ") + "\(slip.typed) → \(slip.meant)")
                        .font(.headline)
                    HStack {
                        Text(slip.corrected).font(.title3)
                        Spacer()
                        Button(Loc("Sửa", "Fix")) { sentence = slip.corrected }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            Card {
                if slipFor == sentence {
                    let findings = Grammar.shared.review(sentence, language: language)
                    Text(styled(NihongoKeyboardView.render(findings, sentence: sentence, language: language, slip: slip)))
                    let related = relatedTerms(findings)
                    if !related.isEmpty {
                        Divider()
                        Text(Loc("Xem trong thư viện", "See in the library")).font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                        FlowLayout(spacing: 8) {
                            ForEach(related, id: \.title) { item in
                                NavigationLink { RelatedGrammarView(title: item.title, query: item.query) } label: {
                                    Text(item.title).font(.subheadline).foregroundStyle(Brand.red)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Brand.red.opacity(0.1), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    ProgressView()
                }
            }
        }
    }

    /// The grammar points found in the sentence that have Japanese to look up in the library.
    private func relatedTerms(_ findings: [Grammar.Finding]) -> [(title: String, query: String)] {
        var seen = Set<String>()
        return findings.filter { $0.kind == .pattern }.compactMap { finding in
            guard let query = GrammarLibrary.japaneseTerms(finding.title),
                  !library.search(query, headingsOnly: true).isEmpty,
                  seen.insert(finding.title).inserted else { return nil }
            return (finding.title, query)
        }
    }

    // MARK: Library

    private var levels: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Loc("Thư viện ngữ pháp JLPT", "JLPT grammar library")).font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary).padding(.leading, 4)
            HStack(spacing: 6) {
                ForEach(GrammarLibrary.levels, id: \.self) { value in
                    Button { level = value } label: {
                        Text("N\(value)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(level == value ? Color.white : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(level == value ? AnyShapeStyle(Brand.red) : AnyShapeStyle(Brand.card),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(Loc("%1$@ · %2$@ điểm", "%1$@ · %2$@ points", GrammarLibrary.levelName(level),
                     String(library.points(level: level).count)))
                .font(.footnote).foregroundStyle(.secondary).padding(.leading, 4)
        }
    }

    private func pointList(_ points: [GrammarLibrary.Point], showLevel: Bool) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(points) { point in
                NavigationLink { GrammarPointView(point: point) } label: {
                    GrammarPointRow(point: point, language: language, showLevel: showLevel)
                        .padding(.horizontal, 16).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                if point.id != points.last?.id { Divider().padding(.leading, 16) }
            }
        }
        .padding(.vertical, 6)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            content()
        }
    }

    // MARK: Natural phrasing (Pro)

    @ViewBuilder private var natural: some View {
        Card {
            if !store.isPro {
                LockedRow(title: Loc("Gợi ý cách nói tự nhiên", "Suggest natural phrasing"),
                          detail: Loc("Mô hình của Apple đề xuất cách người bản xứ nói câu này.",
                                    "Apple's model suggests how a native speaker would say it.")) { showPlans = true }
            } else if NaturalPhrasing.isAvailable {
                Button {
                    Task { await suggest() }
                } label: {
                    Label(Loc("Gợi ý cách nói tự nhiên hơn", "Suggest a more natural way to say it"), systemImage: "sparkles")
                }
                .disabled(thinking || sentence.isEmpty)
                if thinking { ProgressView() }
            } else {
                Text(NaturalPhrasing.unavailableReason(language) ?? "").foregroundStyle(.secondary)
            }
            if let naturalMessage { Text(naturalMessage).foregroundStyle(.secondary) }
            if let suggestion, !suggestion.isUnchanged {
                Button {
                    sentence = suggestion.sentence
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(suggestion.sentence).font(.title3).foregroundStyle(.primary)
                        if let translation = translations[suggestion.sentence] {
                            Text("= " + translation).font(.subheadline).foregroundStyle(.primary)
                        }
                        if !suggestion.note.isEmpty { Text(suggestion.note).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .multilineTextAlignment(.leading)
                }
            }
        }
    }

    @MainActor
    private func suggest() async {
        thinking = true
        naturalMessage = nil
        defer { thinking = false }
        switch await NaturalPhrasing.suggest(for: sentence, language: language, split: { NihongoDictionary.shared.words(in: $0) }) {
        case .success(let item?) where item.isUnchanged:
            suggestion = nil
            naturalMessage = Loc("Câu này đã tự nhiên rồi.", "This already sounds natural.")
        case .success(let item?):
            suggestion = item
            if translations[item.sentence] == nil,
               let translation = await SentenceTranslator.shared.translateNow(item.sentence, to: language) {
                translations[item.sentence] = translation
            }
        case .success(nil):
            suggestion = nil
            naturalMessage = Loc("Không có gợi ý.", "No suggestion.")
        case .failure(.unavailable(let reason)), .failure(.failed(let reason)): naturalMessage = reason
        }
    }
}
