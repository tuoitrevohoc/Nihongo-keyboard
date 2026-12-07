import SwiftUI
import UIKit

/// "Customize your keyboard": the real keyboard on top, typing 今日はいい天気, and its
/// options below. Each change is saved for the keyboard extension (through the
/// app group) and shown on the preview at once.
struct CustomizeKeyboardView: View {
    @EnvironmentObject private var store: ProStore
    @EnvironmentObject private var keyboard: KeyboardStatus
    @State private var haptics = KeyboardSettings.keyHaptics
    @State private var japaneseMarks = KeyboardSettings.japanesePunctuation
    @State private var readingStyle = KeyboardSettings.readingStyle
    @State private var kanaLayout = KeyboardSettings.kanaLayout
    @State private var learnsPicks = LearnedWords.isEnabled
    @State private var confirmForget = false
    @State private var forgotten = false
    @State private var translates = KeyboardSettings.translatesSentence
    @State private var hint = KeyboardSettings.candidateHint
    @State private var doubleSpace = KeyboardSettings.doubleSpacePeriod
    @State private var translationStatus = "…"
    @State private var showPlans = false
    @State private var downloading = false
    /// Bumped on every change, so the preview reloads its settings.
    @State private var revision = 0

    var body: some View {
        VStack(spacing: 0) {
            KeyboardPreview(revision: revision, mayTranslate: canTranslate)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.primary.opacity(0.06)))
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)
            List {
                meaningSection
                candidateSection
                typingSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            // Rows fade out under the preview instead of being cut off.
            .overlay(alignment: .top) {
                LinearGradient(colors: [Brand.screen, Brand.screen.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 16)
                    .allowsHitTesting(false)
            }
        }
        .background(Brand.screen.ignoresSafeArea())
        .navigationTitle(Loc("Tùy chỉnh bàn phím", "Customize your keyboard"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toggleStyle(PlainSwitchStyle())
        .tint(Brand.red)
        .sheet(isPresented: $showPlans) { PlansView() }
        .task(id: GlossLanguage.current) { translationStatus = await SentenceTranslator.status(GlossLanguage.current) }
        .confirmationDialog(Loc("Xoá mọi thứ bàn phím đã học từ lựa chọn của bạn?", "Forget everything the keyboard learned from your picks?"),
                            isPresented: $confirmForget, titleVisibility: .visible) {
            Button(Loc("Xoá dữ liệu đã học", "Forget what was learned"), role: .destructive) {
                LearnedWords.requestForget()
                forgotten = true
            }
        }
    }

    // MARK: - Sections

    private var meaningSection: some View {
        Section {
            Toggle(isOn: Binding(get: { translates && canTranslate },
                                 set: { translates = $0; KeyboardSettings.translatesSentence = $0; revision += 1 })) {
                OptionLabel(symbol: "character.bubble", color: .indigo,
                            title: Loc("Dịch cả câu", "Translate the whole sentence"),
                            detail: sentenceDetail, pro: !store.isPro)
            }
            .disabled(!canTranslate)
            if !store.isPro {
                Button(Loc("Xem các gói", "See plans")) { showPlans = true }
            } else if canTranslate, translationStatus == "supported" {
                if #available(iOS 18.0, *) {
                    TranslationDownloadButton(language: GlossLanguage.current, downloading: $downloading) {
                        Task { translationStatus = await SentenceTranslator.status(GlossLanguage.current) }
                    }
                }
            }
        } header: {
            Text(Loc("Dòng nghĩa", "Meaning line"))
        }
    }

    private var candidateSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                OptionLabel(symbol: "captions.bubble", color: .orange,
                            title: Loc("Dưới mỗi gợi ý", "Under each candidate"),
                            detail: Loc("Dòng chữ nhỏ dưới mỗi chữ trên thanh gợi ý", "The small line under each word on the bar"))
                Picker(Loc("Dưới mỗi gợi ý", "Under each candidate"), selection: $hint) {
                    Text(Loc("Tắt", "Off")).tag(CandidateHint.off)
                    Text(Loc("Cách đọc", "Reading")).tag(CandidateHint.reading)
                    Text(store.isPro ? Loc("Nghĩa", "Meaning") : Loc("Nghĩa · Pro", "Meaning · Pro")).tag(CandidateHint.meaning)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: hint) { new in
                    // Meanings under the candidates are Nihongo Pro: show the plans instead.
                    if new == .meaning, !store.isPro {
                        hint = KeyboardSettings.candidateHint
                        showPlans = true
                        return
                    }
                    KeyboardSettings.candidateHint = new
                    revision += 1
                }
                .onChange(of: store.isPro) { _ in hint = KeyboardSettings.candidateHint; revision += 1 }
            }
            .padding(.vertical, 4)
            Toggle(isOn: $learnsPicks) {
                OptionLabel(symbol: "sparkles", color: .purple,
                            title: Loc("Học từ lựa chọn", "Learn from my picks"),
                            detail: Loc("Câu bạn chọn được xếp cao hơn lần sau", "Sentences you pick rank higher next time"))
            }
            .onChange(of: learnsPicks) { LearnedWords.isEnabled = $0 }
            Button(Loc("Xoá dữ liệu đã học", "Forget what was learned"), role: .destructive) { confirmForget = true }
        } header: {
            Text(Loc("Thanh gợi ý", "Candidate bar"))
        } footer: {
            Text(forgotten
                 ? Loc("Đã xoá. Bàn phím quên theo lần mở tiếp theo.", "Forgotten. The keyboard forgets the next time it opens.")
                 : Loc("Nihongo chỉ đếm từ nào đi sau từ nào, không lưu nguyên câu, và không học trong ô email, số điện thoại, mã hay mật khẩu.",
                       "Nihongo only counts which word followed which, never keeps whole sentences, and learns nothing in email, phone, code or password fields."))
        }
    }

    private var typingSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                OptionLabel(symbol: "keyboard", color: .red,
                            title: Loc("Cách gõ tiếng Nhật", "Type Japanese with"),
                            detail: kanaLayout == .flick
                                ? (UIDevice.current.userInterfaceIdiom == .pad
                                    ? Loc("Bảng 50 âm trên iPad; bàn phím nổi dùng flick như iPhone",
                                          "The 50-sound table on iPad; the floating keyboard flicks like iPhone")
                                    : Loc("Chạm để gõ chữ giữa phím, vuốt trái, lên, phải, xuống để gõ các chữ còn lại",
                                          "Tap for the kana in the middle, flick left, up, right or down for the others"))
                                : Loc("Gõ romaji, chữ kana hiện ra khi bạn gõ", "Type romaji; the kana appear as you go"))
                Picker(Loc("Cách gõ tiếng Nhật", "Type Japanese with"), selection: $kanaLayout) {
                    Text(verbatim: "Romaji  QWERTY").tag(KanaLayout.romaji)
                    Text(verbatim: UIDevice.current.userInterfaceIdiom == .pad ? "Kana  かな" : "Kana  フリック").tag(KanaLayout.flick)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: kanaLayout) { KeyboardSettings.kanaLayout = $0; revision += 1 }
            }
            .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 12) {
                OptionLabel(symbol: "character.cursor.ibeam", color: .teal,
                            title: Loc("Viết cách đọc bằng", "Show readings in"),
                            detail: Loc("Dưới gợi ý, khi tra từ và trong từ điển", "Under candidates, in lookups and in the dictionary"))
                Picker(Loc("Viết cách đọc bằng", "Show readings in"), selection: $readingStyle) {
                    Text(verbatim: "かな  たべる").tag(ReadingStyle.kana)
                    Text(verbatim: "Romaji  taberu").tag(ReadingStyle.romaji)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: readingStyle) { KeyboardSettings.readingStyle = $0; revision += 1 }
            }
            .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 12) {
                OptionLabel(symbol: "textformat", color: .blue,
                            title: Loc("Dấu câu khi gõ tiếng Nhật", "Punctuation in Japanese"),
                            detail: nil)
                Picker(Loc("Dấu câu khi gõ tiếng Nhật", "Punctuation in Japanese"), selection: $japaneseMarks) {
                    Text(Loc("Kiểu Nhật  、。", "Japanese  、。")).tag(true)
                    Text(Loc("Kiểu Tây  , .", "Western  , .")).tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: japaneseMarks) { KeyboardSettings.japanesePunctuation = $0; revision += 1 }
            }
            .padding(.vertical, 4)
            Toggle(isOn: $haptics) {
                OptionLabel(symbol: "hand.tap", color: .green,
                            title: Loc("Rung nhẹ khi gõ phím", "Vibrate on key press"),
                            detail: keyboard.fullAccess == false
                                ? Loc("Cần bật Truy cập đầy đủ", "Needs Full Access")
                                : nil)
            }
            .onChange(of: haptics) { KeyboardSettings.keyHaptics = $0; revision += 1 }
            if keyboard.fullAccess == false {
                Button(Loc("Bật Truy cập đầy đủ", "Turn on Full Access")) { KeyboardStatus.openSettings() }
            }
            Toggle(isOn: $doubleSpace) {
                OptionLabel(symbol: "space", color: .gray,
                            title: Loc("Dấu cách hai lần thành dấu chấm", "Double space adds a period"),
                            detail: Loc("Sau chữ tiếng Nhật là 。, sau chữ cái là \". \"", "Adds 。 after Japanese, \". \" after letters"))
            }
            .onChange(of: doubleSpace) { KeyboardSettings.doubleSpacePeriod = $0; revision += 1 }
        } header: {
            Text(Loc("Gõ phím", "Typing"))
        }
    }

    // MARK: - Sentence translation

    /// Pro, on an iPhone whose Apple Translation works in a keyboard, with the
    /// meaning language supported.
    private var canTranslate: Bool {
        store.isPro && KeyboardSettings.deviceTranslates && translationStatus != "unsupported"
    }

    private var sentenceDetail: String {
        if !store.isPro {
            return Loc("Bản miễn phí hiện nghĩa của từ cuối", "The free version shows the last word's meaning")
        }
        if !canTranslate {
            return Loc("iPhone này chưa dịch được trong bàn phím", "This iPhone can't translate inside a keyboard yet")
        }
        if translationStatus == "supported" {
            return Loc("Tải ngôn ngữ dịch một lần để dịch ngay trên máy", "Download the languages once to translate on the device")
        }
        return Loc("Apple Translation, ngay trên máy", "Apple Translation, on the device")
    }
}

/// A switch drawn as a flat capsule, without the outline the system one now has.
private struct PlainSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 0)
            Capsule()
                .fill(configuration.isOn ? Brand.red : Color(uiColor: .systemFill))
                .frame(width: 51, height: 31)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(.white)
                        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                        .padding(2)
                }
                .opacity(isEnabled ? 1 : 0.5)
                .animation(.easeInOut(duration: 0.2), value: configuration.isOn)
                .onTapGesture { configuration.isOn.toggle() }
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? Text(Loc("Bật", "On")) : Text(Loc("Tắt", "Off")))
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// An option's icon, title and one short line under it.
private struct OptionLabel: View {
    var symbol: String
    var color: Color
    var title: String
    var detail: String?
    var pro = false

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.gradient)
                .frame(width: 30, height: 30)
                .overlay(Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).fixedSize(horizontal: false, vertical: true)
                    if pro { ProBadge() }
                }
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// The keyboard itself over a short text, already typing "jintiantianqihenhao".
private struct KeyboardPreview: UIViewRepresentable {
    var revision: Int
    var mayTranslate: Bool

    func makeUIView(context: Context) -> PreviewKeyboardView { PreviewKeyboardView() }

    @available(iOS 16.0, *)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PreviewKeyboardView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.bounds.width, height: uiView.intrinsicContentSize.height)
    }

    func updateUIView(_ view: PreviewKeyboardView, context: Context) {
        if view.revision != revision || view.mayTranslate != mayTranslate {
            view.revision = revision
            view.mayTranslate = mayTranslate
            view.reload()
        }
    }
}

final class PreviewKeyboardView: UIView, HostContext {
    var revision = 0
    var mayTranslate: Bool {
        get { keyboard.mayTranslate }
        set { keyboard.mayTranslate = newValue }
    }
    /// The text "typed" into; not shown.
    private var text = ""
    private let composer = Composer()
    private lazy var keyboard = NihongoKeyboardView(composer: composer, host: self)
    private var typedDemo = false
    private static let bottomInset: CGFloat = 4

    /// Only the top of the keyboard shows: the meaning line and the candidate bar.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: NihongoKeyboardView.topHeight + Self.bottomInset)
    }

    init() {
        super.init(frame: .zero)
        composer.output = self
        keyboard.showsGlobe = false
        // A picture of the keyboard: it shows the settings and takes no touches.
        keyboard.isUserInteractionEnabled = false
        isUserInteractionEnabled = false
        backgroundColor = keyboard.backgroundColor ?? .systemGray5
        addSubview(keyboard)
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The whole keyboard is laid out; the keys fall below the clipped edge.
        keyboard.frame = CGRect(x: 0, y: 0, width: bounds.width, height: keyboard.intrinsicContentSize.height)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !typedDemo else { return }
        typedDemo = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            "kyouhaiitenki".forEach { self?.composer.type(String($0)) }
        }
    }

    func reload() { keyboard.reloadSettings() }

    // MARK: HostContext

    var textBefore: String? { text }
    var textAfter: String? { "" }
    var selectedText: String? { nil }
    var learnsPicks: Bool { false }
    func moveCursor(by offset: Int) {}
    func insertText(_ string: String) {
        text += string
        keyboard.hostTextChanged()
    }
    func deleteBackward() {
        guard !text.isEmpty else { return }
        text.removeLast()
        keyboard.hostTextChanged()
    }
}
