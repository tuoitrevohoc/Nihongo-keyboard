import UIKit

/// The host document as far as the keyboard can see it: the text extension's
/// `textDocumentProxy`, or the container app's playground text view.
protocol HostContext: TextOutput {
    var textBefore: String? { get }
    var textAfter: String? { get }
    var selectedText: String? { get }
    /// False in fields for addresses, numbers, codes and the like: picks there are not learned.
    var learnsPicks: Bool { get }
    func moveCursor(by offset: Int)
}

extension HostContext {
    var learnsPicks: Bool { true }
}

/// Colours and fonts shared by the keyboard and the app.
enum Theme {
    static let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.42, blue: 0.40, alpha: 1)
            : UIColor(red: 0.86, green: 0.16, blue: 0.20, alpha: 1)
    }
    /// Nearly clear, so the system's keyboard background shows through. Fully
    /// clear areas of a keyboard extension do not receive touches.
    static let background = UIColor(white: 1, alpha: 0.002)
    // Measured from the system keyboard: every key has the same colour.
    static let key = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 68.0 / 255, alpha: 1) : .white
    }
    static let specialKey = key
    static let pressed = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.34, alpha: 1) : UIColor(red: 0.74, green: 0.77, blue: 0.82, alpha: 1)
    }
}

/// The Nihongo keyboard. From the top:
/// - one area of fixed height, so the keyboard never changes size. It holds the
///   tiles that switch tools, the same everywhere, with predictions below them
///   when there are any. While typing, a card takes their place with the sentence
///   (its last word in bold), its translation or meaning, and the candidates.
///   A "more" button swaps the keys for a list of every candidate and its meaning;
/// - the keys (romaji on QWERTY, turned into kana as you type, or the kana flick
///   pad), or a tool.
/// Key layout and touch handling follow the Zhong keyboard's (and KeyIn's).
final class NihongoKeyboardView: UIView {
    enum Key: Equatable {
        case character(String)
        case shift, backspace, layer, letters, globe, space, enter, script
        /// A flick key: its kana for a tap, then left, up, right and down ("" for none).
        case flick([String])
        /// ゛゜小: cycles the last kana through its voiced and small forms.
        case modifier
        /// Moves the cursor one character back or forward.
        case cursor(Int)
    }

    enum Panel: Equatable {
        case analysis, lookup(String?), grammar, handwriting, candidates

        /// These fill the whole keyboard; the others sit under the candidate bar.
        var isStudy: Bool {
            switch self {
            case .analysis, .lookup, .grammar: return true
            case .handwriting, .candidates: return false
            }
        }
    }

    private enum Page { case letters, numbers, symbols }

    /// Key sizes and spacing, measured from the system keyboard (iOS 27). The iPad
    /// sizes keep Apple's key height, gaps and margins for the nearest screen width.
    struct Metrics: Equatable {
        var pad = false
        var keyHeight: CGFloat
        var rowGap: CGFloat
        var keyGap: CGFloat
        var side: CGFloat
        var bottom: CGFloat
        var corner: CGFloat = 8.5
        var letterSize: CGFloat = 23
        var textScale: CGFloat = 1
        var symbolSize: CGFloat = 17
        var top: CGFloat = 5
        var rowPitch: CGFloat { keyHeight + rowGap }
        var keysHeight: CGFloat { top + rowPitch * 3 + keyHeight + bottom }

        static let phone = Metrics(keyHeight: 43, rowGap: 11, keyGap: 6.3, side: 3.9, bottom: 1)

        /// Keyboard width -> sizes, for iPad mini, 11-inch and 13-inch in both orientations.
        private static let pads: [(width: CGFloat, metrics: Metrics)] = [
            (744, Metrics(pad: true, keyHeight: 55.5, rowGap: 9, keyGap: 12, side: 6, bottom: 28, corner: 9, letterSize: 21, symbolSize: 18)),
            (820, Metrics(pad: true, keyHeight: 55, rowGap: 9, keyGap: 10, side: 9, bottom: 28, corner: 9, letterSize: 21, symbolSize: 18)),
            (1032, Metrics(pad: true, keyHeight: 61, rowGap: 7, keyGap: 7, side: 3.5, bottom: 24, corner: 10, letterSize: 21, symbolSize: 18)),
            (1133, Metrics(pad: true, keyHeight: 75, rowGap: 11, keyGap: 14, side: 7, bottom: 30, corner: 11, letterSize: 25.5, textScale: 1.12, symbolSize: 19)),
            (1180, Metrics(pad: true, keyHeight: 72.5, rowGap: 12, keyGap: 14, side: 15, bottom: 31, corner: 11, letterSize: 25.5, textScale: 1.12, symbolSize: 19)),
            (1376, Metrics(pad: true, keyHeight: 79, rowGap: 9, keyGap: 10, side: 5, bottom: 24, corner: 11, letterSize: 25.5, textScale: 1.12, symbolSize: 19)),
        ]

        /// Narrow iPad keyboards (floating, Slide Over) keep the iPhone layout.
        static func forWidth(_ width: CGFloat, pad: Bool) -> Metrics {
            guard pad, width >= 600 else { return phone }
            return pads.min { abs($0.width - width) < abs($1.width - width) }!.metrics
        }
    }

    private(set) var metrics = Metrics.phone

    private var layoutWidth: CGFloat {
        if bounds.width > 0 { return bounds.width }
        return window?.bounds.width ?? UIScreen.main.bounds.width
    }

    /// Picks the sizes for the current width; a change re-lays the keys and the height.
    private func updateMetrics() {
        let new = Metrics.forWidth(layoutWidth, pad: traitCollection.userInterfaceIdiom == .pad)
        guard new != metrics else { return }
        metrics = new
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout() // hosts that size the keyboard by hand (the playground)
        rebuild()
    }

    let composer: Composer
    weak var host: HostContext? { didSet { composer.output = host } }
    var showsGlobe = true { didSet { if showsGlobe != oldValue { rebuild() } } }
    /// A real control over the globe key's slot. The input view controller adds
    /// `handleInputModeList(from:with:)` as its target for `.allTouchEvents`, as
    /// Apple documents: the system needs a control that receives the touches
    /// itself, so a tap goes to the next keyboard and a long press lists them.
    let globeButton = UIButton(type: .custom)
    var returnTitle: String? { didSet { if returnTitle != oldValue { rebuild() } } }

    /// Japanese (true) or plain Latin letters.
    private var japanese = true
    private(set) var panel: Panel? { didSet { panelChanged(from: oldValue) } }

    /// What fills the area above the keys.
    private enum TopArea { case tiles, predictions, composing }
    /// Set with the bar, not read from the composer: a key press reaches the
    /// composer before the bar is refreshed, and layout can run in between.
    private var topArea = TopArea.tiles

    // Tiles
    private let tileRow = UIStackView()
    private var tiles: [StudyPanel.Tab: StudyTile] = [:]

    // Candidate card: the meaning line over the candidate bar, or just the bar
    private let candidateCard = UIView()
    private let meaningLine = UIView()
    private let sentenceLabel = UILabel()
    private let glossLabel = UILabel()
    private let bar = UIScrollView()
    /// Holds the bar and fades its right end, so a row cut by the ⌄ button reads
    /// as "more to the right", not as the end of the list.
    private let barFade = UIView()
    private let barFadeMask = CAGradientLayer()
    private let moreButton = UIButton(type: .system)
    private var chips: [CandidateChip] = []
    private var chipItems: [BarItem] = []

    // Keys
    private let keyArea = UIView()
    private var keyViews: [(key: Key, view: KeyCap)] = []
    private var page = Page.letters
    private var shifted = false
    private var capsLock = false
    private var lastShiftTap = Date.distantPast
    /// A word started with Shift or Caps Lock is written in plain letters, not
    /// romaji, until a space or a mark ends it.
    private var latinWord = false
    /// When space last put a space in the text, for "two spaces end the sentence".
    private var lastSpaceAt = Date.distantPast
    // The options from the app's "Customize the keyboard" screen, read when the keyboard comes up.
    private var translatesSentence = KeyboardSettings.translatesSentence
    /// The app's preview turns this off where the device can't translate, so it
    /// shows the word's meaning rather than a warning.
    var mayTranslate = true
    private var candidateHint = KeyboardSettings.candidateHint
    private var doubleSpacePeriod = KeyboardSettings.doubleSpacePeriod
    private var keyHaptics = KeyboardSettings.keyHaptics
    private var japaneseMarks = KeyboardSettings.japanesePunctuation
    private var readingStyle = KeyboardSettings.readingStyle
    /// The Japanese keys in use: the app's choice when the keyboard comes up, then
    /// whatever the script key cycled to (かな → Romaji → ABC → かな).
    private var kanaLayout = KeyboardSettings.kanaLayout
    /// The app's choice as last read, so only a change there resets `kanaLayout`.
    private var chosenLayout = KeyboardSettings.kanaLayout
    /// Japanese-mode punctuation: Japanese marks (、。) unless the person prefers Western ones.
    private var fullWidth: Bool { japanese && japaneseMarks }
    private var repeatTimer: Timer?
    private var didRepeat = false
    private let bubble = UILabel()
    private let flickGuide = FlickGuide()
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    /// The light tap on each key, unless turned off in the app.
    private var haptics: UIImpactFeedbackGenerator? { keyHaptics ? feedback : nil }

    // Panels
    private var panelView: UIView?
    private var handwritingCanvas: HandwritingCanvas?
    private var handwritingResults: [String] = []
    private var recognition = 0
    private var studyPanel: StudyPanel?
    private var grammarFindings: [Grammar.Finding] = []
    private var grammarSentence: (text: String, cursorOffset: Int) = ("", 0)
    private var candidateList: CandidateList?
    private enum NaturalState { case idle, loading, done(NaturalPhrasing.Suggestion), failed(String) }
    private var natural = NaturalState.idle
    /// The sentence `natural` belongs to; a different sentence starts over.
    private var naturalSentence = ""
    private enum ModelCheckState { case idle, loading, done(GrammarCheck.Report), failed }
    private var modelCheck = ModelCheckState.idle
    /// The check `modelCheck` belongs to, from `GrammarCheck.key`.
    private var modelCheckKey = ""
    /// A one-key romaji slip in the sentence (NihongoDictionary.slip), looked for off the main thread.
    private enum SlipState { case idle, loading, done(NihongoDictionary.Slip?) }
    private var slipCheck = SlipState.idle
    private var slipSentence = ""
    /// The tone check's model part, asked for with a tap: rules run on their own.
    private enum ToneState { case idle, loading, done(ToneCheck.Verdict), failed(String) }
    private var tone = ToneState.idle
    /// The check `tone` belongs to, from `ToneCheck.key`.
    private var toneKey = ""
    private var toneAudience = ToneAudience.saved

    // Translate card (Dịch): the line written before the cursor with another
    // keyboard, and its Japanese, which replaces it with a tap.
    private var translating = false
    /// The line on the card; nil when there is nothing before the cursor to translate.
    private var translateSource: String?
    /// The line's language, as recognized; the meaning language when unsure.
    private var translateLanguage = GlossLanguage.english
    /// The Japanese, and the line it is for.
    private var translation: (source: String, japanese: String)?
    private var translationWaiting = false
    /// Closes the card; any key does the same.
    private let closeTranslateButton = UIButton(type: .system)

    private let dictionary = NihongoDictionary.shared
    private var glossLanguage = GlossLanguage.current

    static let tileHeight: CGFloat = 54
    /// Tall enough for a candidate and its short meaning under it.
    static let barHeight: CGFloat = 40
    static let sentenceRowHeight: CGFloat = 20
    static let glossLines = 2
    static let margin: CGFloat = 6
    static let cardY: CGFloat = 4
    static let cardHeight: CGFloat = 96
    static let modelCheckPatience: TimeInterval = 20
    static let tonePatience: TimeInterval = 30
    static var topHeight: CGFloat { cardY + cardHeight + 2 }

    init(composer: Composer, host: HostContext) {
        self.composer = composer
        self.host = host
        super.init(frame: .zero)
        composer.output = host
        backgroundColor = Theme.background

        tileRow.distribution = .fillEqually
        tileRow.spacing = 6
        buildTiles()
        addSubview(tileRow)

        candidateCard.backgroundColor = Theme.card
        candidateCard.layer.cornerRadius = 16
        candidateCard.layer.cornerCurve = .continuous
        candidateCard.layer.shadowColor = UIColor.black.cgColor
        candidateCard.layer.shadowOpacity = 0.06
        candidateCard.layer.shadowRadius = 4
        candidateCard.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(candidateCard)

        sentenceLabel.font = .systemFont(ofSize: Self.sentenceSize)
        sentenceLabel.lineBreakMode = .byTruncatingHead
        sentenceLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        glossLabel.font = .systemFont(ofSize: Self.glossSize)
        glossLabel.numberOfLines = Self.glossLines
        glossLabel.textColor = .secondaryLabel
        glossLabel.lineBreakMode = .byTruncatingTail
        glossLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        meaningLine.addSubview(sentenceLabel)
        meaningLine.addSubview(glossLabel)
        addSubview(meaningLine)

        bar.showsHorizontalScrollIndicator = false
        if #available(iOS 26.0, *) {
            for edge in [bar.topEdgeEffect, bar.bottomEdgeEffect, bar.leftEdgeEffect, bar.rightEdgeEffect] {
                edge.isHidden = true
            }
        }
        barFade.addSubview(bar)
        barFadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        barFadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        barFadeMask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
        barFade.layer.mask = barFadeMask
        addSubview(barFade)
        // The ⌄ button as a round, tinted key: plainly something to press, that
        // opens the full list, rather than a stray arrow at the end of the row.
        var more = UIButton.Configuration.filled()
        more.cornerStyle = .capsule
        more.baseBackgroundColor = Theme.selectedTile
        more.baseForegroundColor = Theme.studyBlue
        more.contentInsets = .zero
        moreButton.configuration = more
        setMoreIcon(open: false)
        moreButton.accessibilityLabel = glossLanguage.text("Thêm", "More")
        moreButton.addAction(UIAction { [weak self] _ in self?.toggle(.candidates) }, for: .touchUpInside)
        addSubview(moreButton)
        closeTranslateButton.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 20)), for: .normal)
        closeTranslateButton.tintColor = .tertiaryLabel
        closeTranslateButton.accessibilityLabel = glossLanguage.text("Thoát dịch", "Close translate")
        closeTranslateButton.isHidden = true
        closeTranslateButton.addAction(UIAction { [weak self] _ in self?.setTranslating(false) }, for: .touchUpInside)
        addSubview(closeTranslateButton)

        addSubview(keyArea)
        globeButton.accessibilityLabel = "Next keyboard"
        globeButton.isHidden = true
        globeButton.addAction(UIAction { [weak self] _ in self?.globePressed(true) }, for: [.touchDown, .touchDragEnter])
        globeButton.addAction(UIAction { [weak self] _ in self?.globePressed(false) },
                              for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        addSubview(globeButton)
        isMultipleTouchEnabled = true
        keyArea.isUserInteractionEnabled = false
        bubble.textAlignment = .center
        bubble.font = .systemFont(ofSize: 30)
        bubble.backgroundColor = Theme.key
        bubble.layer.cornerRadius = 10
        bubble.layer.masksToBounds = true
        bubble.isHidden = true
        addSubview(bubble)
        flickGuide.isHidden = true
        addSubview(flickGuide)
        composer.onChange = { [weak self] in self?.updateBar() }
        rebuild()
        updateBar()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        // Before the first layout the width is the window's, so ask for that size directly.
        let sizes = Metrics.forWidth(layoutWidth, pad: traitCollection.userInterfaceIdiom == .pad)
        return CGSize(width: UIView.noIntrinsicMetric, height: Self.topHeight + sizes.keysHeight)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMetrics()
    }

    private var output: HostContext? { host }

    /// The host's text changed (typing, cursor moves): refresh what depends on it.
    func hostTextChanged() {
        // The line on the translate card was changed or left: back to the keys.
        if translating, writtenToTranslate != translateSource { setTranslating(false) }
        if !composer.isComposing { updateBar() }
        if panel == .grammar || panel == .analysis { refreshReview() }
    }

    /// Whether the Composer still owns the text before the cursor.
    func owns(textBefore: String?) -> Bool {
        composer.owns(textBefore: textBefore)
    }

    /// Settings may have changed in the app while the keyboard was away.
    func reloadSettings() {
        LearnedWords.shared.applyRequests()
        // Pro may have been bought, or run out, while the keyboard was away.
        if StudyPanel.Tab.visible != tileTabs {
            if translating, !NihongoPro.isActive { setTranslating(false) }
            buildTiles()
            updateTiles()
            refreshPanel()
        }
        // The user has usually just written the line with another keyboard.
        if translating { refreshTranslation() }
        let options = (KeyboardSettings.translatesSentence && mayTranslate, KeyboardSettings.candidateHint, KeyboardSettings.doubleSpacePeriod)
        if options != (translatesSentence, candidateHint, doubleSpacePeriod) {
            (translatesSentence, candidateHint, doubleSpacePeriod) = options
            updateBar()
        }
        keyHaptics = KeyboardSettings.keyHaptics
        if KeyboardSettings.readingStyle != readingStyle {
            readingStyle = KeyboardSettings.readingStyle
            updateBar()
        }
        if KeyboardSettings.japanesePunctuation != japaneseMarks || KeyboardSettings.kanaLayout != chosenLayout {
            japaneseMarks = KeyboardSettings.japanesePunctuation
            if KeyboardSettings.kanaLayout != chosenLayout {
                chosenLayout = KeyboardSettings.kanaLayout
                kanaLayout = chosenLayout
                japanese = true
            }
            rebuild()
        }
        let language = GlossLanguage.current
        guard language != glossLanguage else { return }
        glossLanguage = language
        moreButton.accessibilityLabel = language.text("Thêm", "More")
        closeTranslateButton.accessibilityLabel = language.text("Thoát dịch", "Close translate")
        rebuild()
        updateBar()
        refreshPanel()
    }

    // MARK: Romaji left behind

    /// Romaji still being typed when the keyboard went away (another app or field)
    /// or the cursor moved. Its kana stay in the document; typing on right after
    /// them takes them up again, so watashiha, a trip elsewhere, then gakuseidesu
    /// still gives 私は学生です. Kept in the extension's defaults: the system may
    /// start a new keyboard for the return.
    private enum LeftRomaji {
        private static let key = "leftRomaji"

        /// The letters as typed, and the kana as they read in the document.
        static func save(raw: String, written: String) {
            UserDefaults.standard.set([raw, written], forKey: key)
        }

        static func load() -> (raw: String, written: [String])? {
            guard let parts = UserDefaults.standard.stringArray(forKey: key),
                  let raw = parts.first, !raw.isEmpty else { return nil }
            return (raw, Array(Set(parts.filter { !$0.isEmpty })).sorted { $0.count > $1.count })
        }

        static func clear() { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// Call before the composition is committed or dropped for a reason other than
    /// the typist finishing it.
    func rememberLeftRomaji() {
        guard japanese, composer.isComposing else { return }
        LeftRomaji.save(raw: composer.raw, written: composer.preedit)
    }

    /// Takes the left romaji up again when the text before the cursor still ends
    /// with its kana. `forget` drops it when it does not, as a key press elsewhere
    /// means it is no longer wanted; on appearing the host may not have said yet.
    @discardableResult
    func resumeLeftRomaji(forget: Bool) -> Bool {
        guard japanese, !composer.isComposing, let left = LeftRomaji.load() else { return false }
        guard let before = host?.textBefore, !before.isEmpty,
              let written = left.written.first(where: { before.hasSuffix($0) }) else {
            if forget { LeftRomaji.clear() }
            return false
        }
        LeftRomaji.clear()
        for _ in 0..<written.count { output?.deleteBackward() }
        for letter in left.raw { composer.type(String(letter)) }
        return true
    }

    // MARK: Keys

    private var rows: [[Key]] {
        if usesKana { return metrics.pad ? gojuonRows : flickRows }
        return metrics.pad ? padRows : phoneRows
    }

    /// Kana keys when typing Japanese letters: the flick pad on iPhone-sized
    /// keyboards, the 50-sound table on iPad, as Apple's Kana keyboard does.
    private var usesKana: Bool { kanaLayout == .flick && japanese && page == .letters }

    /// Apple's iPad Kana keyboard: the 50-sound table read right to left (あ column
    /// on the right, わ on the left), a column of marks before it, then delete,
    /// ゛゜小 and return; numbers, ABC, space and the cursor keys below.
    private var gojuonRows: [[Key]] {
        let marks = fullWidth ? ["、", "。", "？", "！", "・"] : [",", ".", "?", "!", "・"]
        let parens = fullWidth ? ["（", "）"] : ["(", ")"]
        let columns: [[String]] = [
            marks, ["わ", "を", "ん", "ー", "〜"], ["ら", "り", "る", "れ", "ろ"],
            ["や", parens[0], "ゆ", parens[1], "よ"],
            ["ま", "み", "む", "め", "も"], ["は", "ひ", "ふ", "へ", "ほ"], ["な", "に", "ぬ", "ね", "の"],
            ["た", "ち", "つ", "て", "と"], ["さ", "し", "す", "せ", "そ"], ["か", "き", "く", "け", "こ"],
            ["あ", "い", "う", "え", "お"],
        ]
        let side: [Key] = [.backspace, .modifier, .enter]
        var rows: [[Key]] = (0..<5).map { r in
            columns.map { Key.flick([$0[r]]) } + (r < side.count ? [side[r]] : [])
        }
        rows.append([.layer] + (showsGlobe ? [.globe] : []) + [.script, .space, .cursor(-1), .cursor(1)])
        return rows
    }

    /// Apple's 12-key arrangement: the kana rows in the middle three columns, the
    /// cursor, numbers and ABC on the left, delete, space and return on the right
    /// (return two rows tall). Each flick key: tap, then left, up, right, down.
    private var flickRows: [[Key]] {
        func flick(_ kana: String) -> Key { .flick(kana.map(String.init)) }
        let parens = fullWidth ? ["（", "）"] : ["(", ")"]
        let marks = fullWidth ? ["、", "。", "？", "！", ""] : [",", ".", "?", "!", ""]
        return [
            [.cursor(-1), flick("あいうえお"), flick("かきくけこ"), flick("さしすせそ"), .backspace],
            [.layer, flick("たちつてと"), flick("なにぬねの"), flick("はひふへほ"), .space],
            [.script, flick("まみむめも"), .flick(["や", parens[0], "ゆ", parens[1], "よ"]), flick("らりるれろ"), .enter],
            [showsGlobe ? .globe : .cursor(1), .modifier, .flick(["わ", "を", "ん", "ー", ""]), .flick(marks)],
        ]
    }

    /// What ゛゜小 turns each kana into, in turn: か → が → か, は → ば → ぱ → は, つ → っ → づ → つ.
    static let kanaVariants: [Character: Character] = {
        var next: [Character: Character] = [:]
        let cycles = ["かが", "きぎ", "くぐ", "けげ", "こご", "さざ", "しじ", "すず", "せぜ", "そぞ",
                      "ただ", "ちぢ", "つっづ", "てで", "とど", "はばぱ", "ひびぴ", "ふぶぷ", "へべぺ", "ほぼぽ",
                      "あぁ", "いぃ", "うぅゔ", "えぇ", "おぉ", "やゃ", "ゆゅ", "よょ", "わゎ"]
        for cycle in cycles.map(Array.init) {
            for (i, kana) in cycle.enumerated() { next[kana] = cycle[(i + 1) % cycle.count] }
        }
        return next
    }()

    /// The iPad mini's arrangement, used on every iPad: delete and return at the
    /// ends of the top rows, a shift on each side, comma and period beside them.
    private var padRows: [[Key]] {
        let ends: [Key] = page == .letters ? [.layer, .layer] : [.letters, .letters]
        let bottom = [ends[0]] + (showsGlobe ? [.globe] : []) + [.script, .space, ends[1]]
        switch page {
        case .letters:
            let letters = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { row in
                row.map { Key.character(shifted ? String($0).uppercased() : String($0)) }
            }
            let marks = (fullWidth ? ["、", "。"] : [",", "."]).map { Key.character($0) }
            return [letters[0] + [.backspace], letters[1] + [.enter], [.shift] + letters[2] + marks + [.shift], bottom]
        case .numbers, .symbols:
            let phone = phoneRows
            func characters(_ row: [Key]) -> [Key] { row.filter { if case .character = $0 { return true } else { return false } } }
            return [characters(phone[0]) + [.backspace], characters(phone[1]) + [.enter],
                    [.layer] + characters(phone[2]) + [.layer], bottom]
        }
    }

    private var phoneRows: [[Key]] {
        switch page {
        case .letters:
            let letters = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map { row in
                row.map { Key.character(shifted ? String($0).uppercased() : String($0)) }
            }
            return [letters[0], letters[1], [.shift] + letters[2] + [.backspace], bottomRow]
        case .numbers:
            let second = fullWidth ? ["ー", "/", "：", "；", "（", "）", "¥", "@", "「", "」"]
                : ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""]
            let third = fullWidth ? ["。", "、", "？", "！", "・", "…"] : [".", ",", "?", "!", "'"]
            return [
                "1234567890".map { .character(String($0)) },
                second.map { .character($0) },
                [.layer] + third.map { .character($0) } + [.backspace],
                bottomRow,
            ]
        case .symbols:
            let second = fullWidth ? ["_", "〜", "\\", "|", "-", "＜", "＞", "※", "『", "』"]
                : ["_", "\\", "|", "~", "<", ">", "€", "£", "¥", "•"]
            let third = fullWidth ? ["【", "】", "〒", "♪", "〇", "々"] : [".", ",", "?", "!", "'"]
            return [
                ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="].map { .character($0) },
                second.map { .character($0) },
                [.layer] + third.map { .character($0) } + [.backspace],
                bottomRow,
            ]
        }
    }

    private var bottomRow: [Key] {
        let comma: Key = .character(fullWidth ? "、" : ",")
        return [page == .letters ? .layer : .letters] + (showsGlobe ? [.globe] : []) + [.script, .space, comma, .enter]
    }

    private func rebuild() {
        let keys = rows.flatMap { $0 }
        if keys.count == keyViews.count {
            keyViews = zip(keys, keyViews).map { key, old in
                configure(old.view, for: key)
                return (key, old.view)
            }
            setNeedsLayout()
            return
        }
        keyViews.forEach { $0.view.removeFromSuperview() }
        keyViews = keys.map { key in
            let cap = KeyCap()
            configure(cap, for: key)
            keyArea.addSubview(cap)
            return (key, cap)
        }
        setNeedsLayout()
    }

    private func configure(_ cap: KeyCap, for key: Key) {
        var color = Theme.specialKey
        var textColor = UIColor.label
        cap.apply(metrics)
        switch key {
        case .flick(let options):
            color = Theme.key
            cap.setFlick(options)
        case .modifier:
            cap.setText("小 ゛゜", size: 15)
        case .cursor(let step):
            cap.setSymbol(step < 0 ? "arrow.left" : "arrow.right")
        case .character(let text):
            color = Theme.key
            let letter = text.count == 1 && text.first!.isLetter && text.first!.isASCII
            cap.setText(text, size: letter ? metrics.letterSize : 21 * metrics.textScale, scaled: false)
        case .shift:
            if shifted { color = Theme.key }
            cap.setSymbol(capsLock ? "capslock.fill" : shifted ? "shift.fill" : "shift")
        case .backspace: cap.setSymbol("delete.left")
        case .layer: cap.setText(page == .numbers ? "#+=" : "123", size: 15)
        case .letters: cap.setText(japanese ? "あいう" : "ABC", size: japanese ? 14 : 16)
        case .globe: cap.setSymbol("globe")
        case .script:
            // The mode a tap goes to next.
            if !japanese { cap.setText("かな", size: 16) }
            else if kanaLayout == .flick { cap.setText("Romaji", size: 13) }
            else { cap.setText("ABC", size: 15) }
        case .space:
            color = Theme.key
            textColor = .tertiaryLabel
            cap.setText(japanese ? "空白" : glossLanguage.text("dấu cách", "space"), size: 14)
        case .enter:
            if let returnTitle {
                color = Theme.studyBlue
                textColor = .white
                cap.setText(returnTitle, size: 15)
            } else {
                cap.setSymbol("return")
            }
        }
        cap.color = color
        cap.textColor = textColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateMetrics()
        rebuild()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateMetrics()
        let w = bounds.width
        let margin = Self.margin
        let inner = w - margin * 2
        let barY = Self.cardY + Self.cardHeight - Self.barHeight
        // A tool fills the keyboard and is see-through, so what it covers must go.
        let covered = panel?.isStudy == true
        tileRow.isHidden = covered || topArea == .composing
        // Always the same place, here and in StudyPanel, so tabs never shift.
        tileRow.frame = CGRect(x: margin, y: Self.cardY, width: inner, height: Self.tileHeight)
        let listOpen = panel == .candidates
        let composing = topArea == .composing
        candidateCard.isHidden = covered || topArea == .tiles
        bar.isHidden = covered || topArea == .tiles || (listOpen && composing)
        barFade.isHidden = bar.isHidden
        // While composing with the list open the card keeps only its top half, and
        // the list takes the rest. Predictions keep theirs: the tiles sit above it.
        candidateCard.frame = !composing ? CGRect(x: margin, y: barY, width: inner, height: Self.barHeight)
            : CGRect(x: margin, y: Self.cardY, width: inner, height: listOpen ? barY - Self.cardY : Self.cardHeight)
        let radius: CGFloat = composing ? 16 : 14
        candidateCard.layer.cornerRadius = radius
        candidateCard.layer.shadowPath = UIBezierPath(roundedRect: candidateCard.bounds, cornerRadius: radius).cgPath
        let moreSpace: CGFloat = listOpen || translating ? 38 : 0
        meaningLine.isHidden = covered || !composing
        closeTranslateButton.isHidden = covered || !translating
        closeTranslateButton.frame = CGRect(x: w - margin - 38, y: Self.cardY + 2, width: 38, height: 34)
        // The translate card's hint has no chip under it, so it may use the bar's room too.
        let meaningBottom = translating && translateSource == nil ? Self.cardY + Self.cardHeight : barY
        meaningLine.frame = CGRect(x: margin, y: Self.cardY, width: inner - moreSpace, height: meaningBottom - Self.cardY)
        layoutMeaningLine()
        let barX = margin + 6
        let moreWidth: CGFloat = moreButton.isHidden ? 0 : 40
        barFade.frame = CGRect(x: barX, y: barY, width: w - margin - moreWidth - barX, height: Self.barHeight)
        bar.frame = barFade.bounds
        CATransaction.begin(); CATransaction.setDisableActions(true)
        barFadeMask.frame = barFade.bounds
        let fade = min(28 / max(barFade.bounds.width, 1), 1)
        barFadeMask.locations = [0, NSNumber(value: 1 - fade), 1]
        CATransaction.commit()
        let moreSide: CGFloat = 30
        let moreY = listOpen && composing ? Self.cardY + 8 : barY
        moreButton.frame = CGRect(x: w - margin - 6 - moreSide, y: moreY + (Self.barHeight - moreSide) / 2, width: moreSide, height: moreSide)
        layoutBar()
        let content = CGRect(x: 0, y: Self.topHeight, width: w, height: bounds.height - Self.topHeight)
        keyArea.frame = content
        // The candidate list also covers the bar it expands, while composing.
        let listTop = composing ? barY : Self.topHeight
        if panel?.isStudy == true {
            panelView?.frame = bounds
        } else {
            panelView?.frame = panel == .candidates
                ? CGRect(x: 0, y: listTop, width: w, height: bounds.height - listTop) : content
        }

        defer { layoutGlobeButton() }
        if usesKana, metrics.pad { layoutGojuonKeys(width: w); return }
        if usesKana { layoutFlickKeys(width: w); return }
        if metrics.pad { layoutPadKeys(width: w); return }
        let gap = metrics.keyGap, side = metrics.side
        let unit = (w - side * 2) / 10
        var index = 0
        for (r, row) in rows.enumerated() {
            let widths = row.map { width(of: $0, in: row, unit: unit) }
            let total = widths.reduce(0, +)
            var x = (w - total) / 2
            for (column, keyWidth) in widths.enumerated() {
                var frame = CGRect(x: x + gap / 2, y: CGFloat(r) * metrics.rowPitch + metrics.top,
                                   width: keyWidth - gap, height: metrics.keyHeight)
                if row.contains(.shift), row[column] == .shift || row[column] == .backspace {
                    let narrow = unit * 1.135
                    if row[column] == .backspace { frame.origin.x = frame.maxX - narrow }
                    frame.size.width = narrow
                }
                guard index < keyViews.count else { break }
                keyViews[index].view.frame = frame
                x += keyWidth; index += 1
            }
        }
    }

    /// The iPad mini's proportions, measured: delete and the right shift are 1.237
    /// letters wide, the second row starts 0.4 of a key pitch in, the small bottom
    /// keys are 1.035 letters and the right one 1.645. The letter width scales so the
    /// top row fills the width; gaps and margins stay Apple's.
    private func layoutPadKeys(width w: CGFloat) {
        let m = metrics
        let gap = m.keyGap, inner = w - m.side * 2
        let wide: CGFloat = 1.237
        let letter = (inner - gap * 10) / (10 + wide)
        let pitch = letter + gap
        var index = 0
        for (r, row) in rows.enumerated() {
            let y = CGFloat(r) * m.rowPitch + m.top
            var widths: [CGFloat] = row.map { _ in letter }
            var x = m.side
            switch r {
            case 0:
                widths[widths.count - 1] = letter * wide
            case 1:
                if row.count == 10 { x += pitch * 0.4 } // a…l and return; ten keys start at the margin
                widths[widths.count - 1] = 0
            case 2 where row.first == .layer:
                // Numbers and symbols: the two layer keys share what the marks leave.
                let marks = CGFloat(row.count - 2)
                let layer = (inner - marks * letter - gap * (marks + 1)) / 2
                widths[0] = layer; widths[widths.count - 1] = layer
            case 2:
                widths[widths.count - 1] = 0
            default:
                for (i, key) in row.enumerated() where key != .space {
                    widths[i] = letter * (i == row.count - 1 ? 1.645 : 1.035)
                }
                if let space = row.firstIndex(of: .space) { widths[space] = 0 }
            }
            // The one key left at zero fills the rest of the row.
            if let fill = widths.firstIndex(of: 0) {
                let used = widths.reduce(0, +) + gap * CGFloat(row.count - 1) + (x - m.side)
                widths[fill] = inner - used
            }
            for keyWidth in widths {
                guard index < keyViews.count else { return }
                keyViews[index].view.frame = CGRect(x: x, y: y, width: keyWidth, height: m.keyHeight)
                x += keyWidth + gap; index += 1
            }
        }
    }

    /// Four rows of five: narrower side columns, return two rows tall.
    private func layoutFlickKeys(width w: CGFloat) {
        let m = metrics, gap = m.keyGap, inner = w - m.side * 2
        let sideColumn = inner * 0.18, middle = (inner - sideColumn * 2) / 3
        let columns = [sideColumn, middle, middle, middle, sideColumn]
        var index = 0
        for (r, row) in rows.enumerated() {
            var x = m.side
            for (column, key) in row.enumerated() {
                guard index < keyViews.count, column < columns.count else { return }
                var height = m.keyHeight
                if key == .enter { height += m.rowPitch }
                keyViews[index].view.frame = CGRect(x: x + gap / 2, y: CGFloat(r) * m.rowPitch + m.top,
                                                    width: columns[column] - gap, height: height)
                x += columns[column]; index += 1
            }
        }
    }

    /// Five rows of kana and a bottom row in the height of the four QWERTY rows,
    /// so the keyboard keeps its size; return covers the last three kana rows.
    private func layoutGojuonKeys(width w: CGFloat) {
        let m = metrics, gap = m.keyGap, inner = w - m.side * 2
        let rowGap = m.rowGap * 0.6
        let height = (m.keysHeight - m.top - m.bottom - rowGap * 5) / 6
        let pitch = height + rowGap
        let unit = (inner - gap * 11) / 12.4
        var index = 0
        for (r, row) in rows.enumerated() {
            let y = m.top + CGFloat(r) * pitch
            var widths: [CGFloat]
            if r < 5 {
                widths = row.map { key in
                    if case .flick = key { return unit }
                    return unit * 1.4
                }
            } else {
                widths = row.map { key in
                    switch key {
                    case .cursor: return unit
                    case .space: return 0
                    default: return unit * 1.4
                    }
                }
                if let space = row.firstIndex(of: .space) {
                    widths[space] = inner - widths.reduce(0, +) - gap * CGFloat(row.count - 1)
                }
            }
            var x = m.side
            for (key, keyWidth) in zip(row, widths) {
                guard index < keyViews.count else { return }
                let tall = key == .enter ? pitch * 2 : 0
                keyViews[index].view.frame = CGRect(x: x, y: y, width: keyWidth, height: height + tall)
                x += keyWidth + gap; index += 1
            }
        }
    }

    private func layoutMeaningLine() {
        let inset: CGFloat = 12
        let width = meaningLine.bounds.width - inset * 2
        sentenceLabel.frame = CGRect(x: inset, y: 3, width: width, height: Self.sentenceRowHeight)
        let y = 3 + Self.sentenceRowHeight
        let room = meaningLine.bounds.height - y
        let fitted = glossLabel.sizeThatFits(CGSize(width: width, height: room)).height
        glossLabel.frame = CGRect(x: inset, y: y, width: width, height: min(fitted, room))
    }

    private static let sentenceSize: CGFloat = 15
    private static let glossSize: CGFloat = 13

    /// Long translations keep their end, where the newest words are. UILabel
    /// only cuts the head of a single line, so this does it for two.
    private func keepingEnd(_ text: String) -> String {
        let width = bounds.width - Self.margin * 2 - 24
        let font = UIFont.systemFont(ofSize: Self.glossSize)
        let limit = font.lineHeight * CGFloat(Self.glossLines) + 1
        func height(_ candidate: String) -> CGFloat {
            (candidate as NSString).boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                 options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil).height
        }
        var kept = Substring(text)
        while !kept.isEmpty, height("…" + kept) > limit, height(String(kept)) > limit || kept.count < text.count {
            kept = kept.dropFirst()
        }
        return kept.count == text.count ? text : "…" + kept
    }

    private func width(of key: Key, in row: [Key], unit: CGFloat) -> CGFloat {
        let fixed = row.filter { $0 != .space }.count
        switch key {
        case .shift, .backspace: return unit * 1.5
        case .layer, .letters, .globe, .script: return unit * 1.25
        case .flick, .modifier, .cursor: return unit
        case .enter: return unit * 1.75
        case .space:
            let others = row.filter { $0 != .space }.map { width(of: $0, in: row, unit: unit) }.reduce(0, +)
            return unit * 10 - others
        case .character:
            if row.contains(.space) { return unit }
            if row.contains(.shift) || (row.contains(.layer) && fixed > 5) {
                return (unit * 10 - unit * 3) / CGFloat(row.count - 2)
            }
            return unit
        }
    }

    // MARK: Touches

    private static let topSlop: CGFloat = 10

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // The globe's control takes its own touches, so the system sees them.
        if panelView == nil, !globeButton.isHidden, globeButton.frame.contains(point) { return globeButton }
        // Panels handle their own touches; keys take every touch in the key area.
        if panelView == nil, point.y >= keyArea.frame.minY - Self.topSlop, bounds.contains(point) { return self }
        return super.hitTest(point, with: event)
    }

    private struct Press {
        var touch: UITouch
        var key: Key
        var view: KeyCap
        var start: CGPoint
        /// For flick keys: 0 for a tap, then 1 left, 2 up, 3 right, 4 down.
        var direction = 0
    }

    private var active: [Press] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard panelView == nil else { return }
        for touch in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            active.forEach(release)
            active.removeAll()
            var point = touch.location(in: keyArea)
            point.y = max(point.y, 0)
            guard let target = keyAt(point), target.key != .globe else { continue }
            target.view.isPressed = true
            active.append(Press(touch: touch, key: target.key, view: target.view, start: touch.location(in: self)))
            UIDevice.current.playInputClick()
            haptics?.impactOccurred()
            haptics?.prepare()
            showBubble(for: target)
            showFlickGuide(for: active[active.count - 1])
            if target.key == .backspace { startRepeating() }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for i in active.indices where touches.contains(active[i].touch) {
            guard case .flick(let options) = active[i].key else { continue }
            let point = active[i].touch.location(in: self)
            let dx = point.x - active[i].start.x, dy = point.y - active[i].start.y
            var direction = 0
            if (dx * dx + dy * dy).squareRoot() > Self.flickDistance {
                direction = abs(dx) > abs(dy) ? (dx < 0 ? 1 : 3) : (dy < 0 ? 2 : 4)
                if direction >= options.count || options[direction].isEmpty { direction = 0 }
            }
            guard direction != active[i].direction else { continue }
            active[i].direction = direction
            flickGuide.choose(direction)
        }
    }

    /// How far a finger moves before a tap becomes a flick.
    private static let flickDistance: CGFloat = 18

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        let ended = active.filter { touches.contains($0.touch) }
        active.removeAll { touches.contains($0.touch) }
        ended.forEach(release)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        touchesEnded(touches, with: event)
    }

    private func release(_ entry: Press) {
        entry.view.isPressed = false
        bubble.isHidden = true
        flickGuide.isHidden = true
        stopRepeating()
        if entry.key == .backspace, didRepeat { return }
        if case .flick(let options) = entry.key {
            typeFlick(options[entry.direction])
            return
        }
        press(entry.key)
    }

    /// Shows the key's kana in a cross around it, the chosen one highlighted.
    private func showFlickGuide(for entry: Press) {
        guard case .flick(let options) = entry.key, options.count > 1 else { return }
        let frame = keyArea.convert(entry.view.frame, to: self)
        flickGuide.show(options, around: frame, metrics: metrics, in: bounds)
        bringSubviewToFront(flickGuide)
    }

    /// A kana goes to the word being typed; the pad's marks work like punctuation keys.
    private func typeFlick(_ text: String) {
        guard !text.isEmpty else { return }
        if translating { setTranslating(false) }
        if japanese, text == "ー" || text.first?.isHiragana == true {
            resumeLeftRomaji(forget: true)
            composer.type(kana: text)
        } else {
            press(.character(text))
        }
    }

    private var globeCap: KeyCap? { keyViews.first { $0.key == .globe }?.view }

    /// Puts the globe's control over its key, with half of each gap around it and
    /// the rest of the keyboard below it, so a tap beside the key still counts.
    private func layoutGlobeButton() {
        guard showsGlobe, panelView == nil, let cap = globeCap else { globeButton.isHidden = true; return }
        var area = keyArea.convert(cap.frame, to: self).insetBy(dx: -metrics.keyGap / 2, dy: -metrics.keyGap / 2)
        area.size.height = max(area.height, bounds.maxY - area.minY)
        globeButton.frame = area
        globeButton.isHidden = false
        bringSubviewToFront(globeButton)
    }

    private func globePressed(_ down: Bool) {
        globeCap?.isPressed = down
        guard down else { return }
        bubble.isHidden = true
        UIDevice.current.playInputClick()
        haptics?.impactOccurred()
        haptics?.prepare()
    }

    private func showBubble(for target: (key: Key, view: KeyCap)) {
        guard case .character(let text) = target.key, !usesKana else { bubble.isHidden = true; return }
        let frame = keyArea.convert(target.view.frame, to: self)
        let height = frame.height * 1.15
        bubble.text = text
        bubble.frame = CGRect(x: frame.midX - (frame.width + 16) / 2, y: frame.minY - height - 2,
                              width: frame.width + 16, height: height)
        bubble.isHidden = false
    }

    /// Thumbs land below what they aim at on the upper rows and above it on the
    /// bottom row (KeyIn's measurements, scaled to this row height).
    private func aimedY(_ y: CGFloat) -> CGFloat {
        let s = metrics.rowPitch / 54
        let stops: [(landed: CGFloat, drawn: CGFloat)] = [(0, 0), (60 * s, 54 * s), (110 * s, 108 * s), (158 * s, 162 * s), (216 * s, 216 * s)]
        for (low, high) in zip(stops, stops.dropFirst()) where y <= high.landed {
            return low.drawn + (y - low.landed) * (high.drawn - low.drawn) / (high.landed - low.landed)
        }
        return y
    }

    private func keyAt(_ landing: CGPoint) -> (key: Key, view: KeyCap)? {
        let point = usesKana && metrics.pad ? landing : CGPoint(x: landing.x, y: aimedY(landing.y))
        guard let plain = keyViews.min(by: { distance(point, $0.view.frame) < distance(point, $1.view.frame) }) else {
            return nil
        }
        let likely = composer.nextLetters
        guard japanese, page == .letters, composer.isComposing, likely != Composer.allLetters,
              case .character = plain.key else { return plain }
        func score(_ entry: (key: Key, view: KeyCap)) -> CGFloat? {
            guard case .character(let text) = entry.key, let c = text.lowercased().unicodeScalars.first,
                  c.isASCII, (97...122).contains(c.value) else { return nil }
            let frame = entry.view.frame
            let dx = (point.x - frame.midX) / frame.width, dy = (point.y - frame.midY) / frame.height
            let d = (dx * dx + dy * dy).squareRoot()
            guard d < 0.9 else { return nil }
            return likely & (1 << (c.value - 97)) != 0 ? d * 0.7 : d
        }
        return keyViews.compactMap { entry in score(entry).map { (entry, $0) } }
            .min { $0.1 < $1.1 }?.0 ?? plain
    }

    private func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return dx * dx + dy * dy
    }

    private func startRepeating() {
        didRepeat = false
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.didRepeat = true
            self?.composer.backspace()
            self?.repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                self?.composer.backspace()
            }
        }
    }

    private func stopRepeating() { repeatTimer?.invalidate(); repeatTimer = nil }

    private func press(_ key: Key) {
        if translating {
            // Return writes the translation; any other key closes the card and works as usual.
            if case .enter = key, translation != nil { writeTranslation(); return }
            setTranslating(false)
        }
        switch key {
        case .character(let text):
            let isLetter = text.count == 1 && text.first.map { $0.isASCII && $0.isLetter } == true
            if japanese, page == .letters, isLetter, shifted || continuesLatinWord {
                // Shift or Caps Lock: the Japanese being typed is written as shown,
                // then the letter as it is (Hello, PDF), outside romaji.
                endComposition()
                output?.insertText(text)
                latinWord = true
                updateBar()
            } else if japanese, page == .letters, isLetter || (text == "'" && composer.isComposing) {
                if isLetter { resumeLeftRomaji(forget: true) }
                composer.type(text.lowercased())
            } else if japanese, text == "ー", !latinWord {
                // The long vowel mark belongs to the word being typed: ra-men → らーめん.
                composer.type("-")
            } else {
                // Punctuation ends the word with the first candidate as shown.
                endComposition()
                latinWord = false
                output?.insertText(text)
                updateBar()
            }
            if shifted, !capsLock { shifted = false; rebuild() }
        case .shift:
            let now = Date()
            if now.timeIntervalSince(lastShiftTap) < 0.3 { capsLock = true; shifted = true }
            else { capsLock = false; shifted.toggle() }
            lastShiftTap = now
            rebuild()
        case .backspace:
            composer.backspace()
            if !composer.isComposing { updateBar() }
        case .layer:
            page = page == .numbers ? .symbols : .numbers
            rebuild()
        case .letters:
            page = .letters
            rebuild()
        case .globe:
            break
        case .flick(let options):
            typeFlick(options[0])
        case .modifier:
            if let last = composer.lastKana, let next = Self.kanaVariants[last] {
                composer.replaceLastKana(with: String(next))
            } else if !composer.isComposing, let last = host?.textBefore?.last, let next = Self.kanaVariants[last] {
                output?.deleteBackward()
                output?.insertText(String(next))
            }
        case .cursor(let step):
            if composer.isComposing { composer.commit() }
            host?.moveCursor(by: step)
            updateBar()
        case .script:
            // かな → Romaji → ABC → かな, from whichever the app chose.
            composer.commit()
            latinWord = false
            if !japanese {
                japanese = true
                kanaLayout = .flick
            } else if kanaLayout == .flick {
                kanaLayout = .romaji
            } else {
                japanese = false
            }
            rebuild()
            updateBar()
        case .space:
            // Space picks the first candidate; outside a word it is a space, and a
            // second one right after a word ends the sentence.
            latinWord = false
            if composer.isComposing {
                confirmComposition()
            } else if let period = periodForDoubleSpace() {
                output?.deleteBackward()
                output?.insertText(period)
                lastSpaceAt = .distantPast
            } else {
                output?.insertText(" ")
                lastSpaceAt = Date()
            }
            if page != .letters { page = .letters; rebuild() }
            updateBar()
        case .enter:
            // Return keeps the kana as typed, as on Apple's Japanese keyboard.
            latinWord = false
            if composer.isComposing { composer.commit() } else { output?.insertText("\n") }
            updateBar()
        }
    }

    // MARK: Meaning line and candidate bar

    private struct BarItem {
        var title: String
        var meaning: String?
        var highlighted: Bool
        var action: () -> Void
    }

    /// What the bar offers now: conversion candidates, handwriting results or
    /// predictions, with the kana each stands for when it is known.
    private var currentWords: (words: [String], readings: [String?], highlightFirst: Bool, pick: (Int, String) -> Void) {
        if composer.isComposing {
            let candidates = withEmoji(conversion)
            return (candidates.map(\.text), candidates.map { $0.replacesAll ? nil : $0.reading }, true, { [weak self] i, _ in
                guard let self, candidates.indices.contains(i) else { return }
                self.choose(candidates[i])
                self.updateBar()
            })
        }
        if panel == .handwriting {
            return (handwritingResults, [String?](repeating: nil, count: handwritingResults.count), true, { [weak self] _, word in self?.insertFromPanel(word) })
        }
        guard japanese else { return ([], [], false, { _, _ in }) }
        let predictions = dictionary.predictions(after: host?.textBefore ?? "")
        return (predictions, [String?](repeating: nil, count: predictions.count), false, { [weak self] _, word in
            self?.output?.insertText(word)
            KeyboardUsage.record(word)
            self?.updateBar()
        })
    }

    /// The conversion candidates for the kana being typed (NihongoDictionary's
    /// search: the likeliest sentence, other conversions, the kana as typed,
    /// then words over the start of the reading), with a slip's fix second.
    private var candidatesFor = ""
    private var candidateCache: [NihongoDictionary.Candidate] = []
    private var conversion: [NihongoDictionary.Candidate] {
        guard composer.isComposing else { return [] }
        let raw = composer.raw
        if raw != candidatesFor {
            candidatesFor = raw
            let reading = composer.reading
            candidateCache = reading.isEmpty ? [] : withSlip(dictionary.candidates(reading), raw: raw)
            if !reading.isEmpty { lookForSlip(raw) }
            candidateCache = withEnglish(candidateCache, raw: raw)
        }
        return candidateCache
    }

    /// The candidates with the English word the letters spell (pdf → PDF, iphone → iPhone):
    /// first when they are not romaji, else second, after the likeliest sentence.
    private func withEnglish(_ candidates: [NihongoDictionary.Candidate], raw: String) -> [NihongoDictionary.Candidate] {
        guard japanese, let word = EnglishWords.word(for: raw.filter(\.isLetter)),
              !candidates.contains(where: { $0.text == word }) else { return candidates }
        var result = candidates
        let index = Romaji.isRomaji(raw) ? min(1, result.count) : 0
        result.insert(.init(text: word, consumed: composer.reading.count, words: [], reading: composer.reading, replacesAll: true), at: index)
        return result
    }

    /// The candidates with an emoji after the first common word that has one
    /// (🐱 after 猫), written in place of all that was typed. Only words that
    /// cover the whole reading count: 猫 alone, not 猫 at the start of 猫が好き.
    private func withEmoji(_ candidates: [NihongoDictionary.Candidate]) -> [NihongoDictionary.Candidate] {
        let reading = composer.reading
        guard japanese,
              let index = candidates.prefix(8).firstIndex(where: {
                  !$0.replacesAll && $0.consumed >= reading.count && EmojiSuggestions.emoji(for: $0.text) != nil
              }),
              let emoji = EmojiSuggestions.emoji(for: candidates[index].text),
              !candidates.contains(where: { $0.text == emoji }) else { return candidates }
        var result = candidates
        result.insert(.init(text: emoji, consumed: reading.count, words: [], reading: reading, replacesAll: true), at: index + 1)
        return result
    }

    /// A one-key slip in the romaji being typed (gakysei for gakusei), found in
    /// the background after a short pause. Its fix is offered second, after the
    /// sentence as typed.
    private var typingSlip: (raw: String, slip: NihongoDictionary.Slip)?
    private var slipPending: DispatchWorkItem?
    private static let slipQueue = DispatchQueue(label: "nihongo.slip", qos: .userInitiated)
    private static let slipLatest = Latest()

    private func withSlip(_ candidates: [NihongoDictionary.Candidate], raw: String) -> [NihongoDictionary.Candidate] {
        guard let typingSlip, typingSlip.raw == raw, let first = candidates.first,
              typingSlip.slip.corrected != first.text else { return candidates }
        let fix = NihongoDictionary.Candidate(text: typingSlip.slip.corrected, consumed: composer.reading.count,
                                              words: [typingSlip.slip.corrected], reading: composer.reading)
        var result = candidates.filter { $0.text != fix.text }
        result.insert(fix, at: 1)
        return result
    }

    /// Notes for the ⌄ list: which candidate fixes a slip.
    private var slipNotes: [String: String] {
        guard composer.isComposing, let typingSlip, typingSlip.raw == composer.raw else { return [:] }
        let slip = typingSlip.slip
        return [slip.corrected: glossLanguage.text("gõ nhầm ", "typo ") + "\(slip.typed) → \(slip.meant)?"]
    }

    private func lookForSlip(_ raw: String) {
        slipPending?.cancel()
        Self.slipLatest.set(raw)
        guard !raw.contains("'"), composer.pendingLetters.isEmpty, raw.count >= 6 else { return }
        let dictionary = dictionary
        let work = DispatchWorkItem {
            Self.slipQueue.async {
                guard Self.slipLatest.get() == raw else { return }
                let start = CFAbsoluteTimeGetCurrent()
                let slip = dictionary.slip(letters: raw)
                #if DEBUG
                print("Nihongo slip \(raw): \(Int((CFAbsoluteTimeGetCurrent() - start) * 1000)) ms → \(slip?.corrected ?? "none")")
                #endif
                guard let slip else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.composer.isComposing, self.composer.raw == raw else { return }
                    self.typingSlip = (raw, slip)
                    guard self.candidatesFor == raw else { return }
                    self.candidateCache = self.withSlip(self.candidateCache, raw: raw)
                    self.updateBar()
                }
            }
        }
        slipPending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// Writes a candidate in place of the kana. One that covers only the start of
    /// the reading leaves the rest composing, so the next word can be picked.
    private func choose(_ candidate: NihongoDictionary.Candidate) {
        let raw = composer.raw
        guard !raw.isEmpty else { return }
        if candidate.replacesAll {
            pickedBefore = nil
            composer.finish(with: candidate.text, rest: "")
            KeyboardUsage.record(candidate.text)
            return
        }
        learn(candidate, raw: raw)
        let reading = composer.reading
        let rest: String
        if candidate.consumed >= reading.count {
            rest = composer.pendingLetters
        } else if let letters = Romaji.letters(raw, forKana: candidate.consumed) {
            rest = String(raw.dropFirst(letters))
        } else {
            rest = Romaji.romaji(String(reading.dropFirst(candidate.consumed)), typing: true) + composer.pendingLetters
        }
        composer.finish(with: candidate.text, rest: rest)
        KeyboardUsage.record(candidate.text)
    }

    /// The last word of a pick that left kana composing, and those letters: the
    /// next pick from them follows that word.
    private var pickedBefore: (word: String, rest: String)?

    /// Counts the words of a pick (LearnedWords), so it ranks higher next time.
    private func learn(_ candidate: NihongoDictionary.Candidate, raw: String) {
        let previous = pickedBefore.flatMap { $0.rest == raw ? $0.word : nil } ?? ""
        pickedBefore = nil
        guard host?.learnsPicks ?? false, let last = dictionary.learn(candidate.words, after: previous) else { return }
        if candidate.consumed < composer.reading.count, let letters = Romaji.letters(raw, forKana: candidate.consumed) {
            pickedBefore = (last, String(raw.dropFirst(letters)))
        }
    }

    /// Space: the first candidate as shown.
    private func confirmComposition() {
        if let first = conversion.first { choose(first) } else { composer.commit() }
    }

    /// Ends the word being typed, if any, with the first candidate as shown.
    private func endComposition() {
        if composer.isComposing, !conversion.isEmpty { confirmComposition() } else { composer.commit() }
    }

    /// Whether a letter goes on a word started with Shift: the text before the
    /// cursor still ends in a letter (backspacing it all away, or moving the
    /// cursor elsewhere, goes back to romaji).
    private var continuesLatinWord: Bool {
        guard latinWord, !composer.isComposing else { return false }
        // Some fields do not say what is before the cursor: trust the word then.
        guard let before = output?.textBefore else { return true }
        return before.last.map { $0.isASCII && $0.isLetter } ?? false
    }

    private func updateBar() {
        if translating { updateTranslateBar(); return }
        let current = currentWords
        var items = current.words.prefix(40).enumerated().map { i, word in
            BarItem(title: word, meaning: hint(word, reading: current.readings.indices.contains(i) ? current.readings[i] : nil),
                    highlighted: i == 0 && current.highlightFirst) { current.pick(i, word) }
        }
        if composer.isComposing, current.words.isEmpty {
            items = [BarItem(title: composer.preedit, meaning: nil, highlighted: true) { [weak self] in self?.composer.commit() }]
        }
        setChips(items)
        moreButton.isHidden = panel?.isStudy == true || (current.words.isEmpty && panel != .candidates)
        if composer.isComposing || (panel == .handwriting && !items.isEmpty) {
            topArea = .composing
        } else {
            topArea = items.isEmpty ? .tiles : .predictions
        }
        bar.setContentOffset(.zero, animated: false)
        updateMeaningLine()
        candidateList?.reload(words: current.words, readings: current.readings, highlightFirst: current.highlightFirst,
                              language: glossLanguage, notes: slipNotes)
        setNeedsLayout()
    }

    private func setChips(_ items: [BarItem]) {
        while chips.count < items.count {
            let chip = CandidateChip()
            chip.tag = chips.count
            chip.addTarget(self, action: #selector(chipTapped(_:)), for: .touchUpInside)
            chip.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(chipHeld(_:))))
            bar.addSubview(chip)
            chips.append(chip)
        }
        for (chip, item) in zip(chips, items) {
            chip.isHidden = false
            chip.set(title: item.title, meaning: item.meaning, highlighted: item.highlighted, divider: !item.highlighted && chip.tag < items.count - 1)
        }
        chips.dropFirst(items.count).forEach { $0.isHidden = true }
        chipItems = items
    }

    /// The word of a sentence the meaning line explains: the last one with a
    /// meaning of its own, rather than a particle or ending after it
    /// (学生です explains 学生, not です).
    private func keyWord(_ sentence: String) -> NihongoDictionary.Entry? {
        let entries = dictionary.segment(sentence)
        return entries.last { entry in
            entry.surface.contains(where: { $0.isKanji || $0.isKatakana }) || entry.surface.count >= 3
        } ?? entries.last
    }

    /// While typing: the sentence with its key word in bold, and that word's
    /// meaning or the sentence's translation. Otherwise nothing.
    private func updateMeaningLine() {
        let sentence: String
        if composer.isComposing {
            if let first = conversion.first, first.replacesAll {
                sentence = first.text
            } else {
                sentence = (conversion.first?.text ?? composer.reading) + composer.pendingLetters
            }
        } else if panel == .handwriting, let first = handwritingResults.first {
            sentence = first
        } else {
            sentence = ""
        }
        updateTiles()
        let idle = sentence.isEmpty
        if idle { showingTranslation = false }
        sentenceLabel.isHidden = idle
        glossLabel.isHidden = idle
        guard !idle else { return }
        let key = keyWord(sentence)
        let text = NSMutableAttributedString()
        let plain: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: Self.sentenceSize), .foregroundColor: UIColor.secondaryLabel]
        if let key, let range = sentence.range(of: key.surface, options: .backwards) {
            text.append(NSAttributedString(string: String(sentence[..<range.lowerBound]), attributes: plain))
            text.append(NSAttributedString(string: key.surface, attributes: [
                .font: UIFont.systemFont(ofSize: Self.sentenceSize, weight: .bold), .foregroundColor: UIColor.label]))
            text.append(NSAttributedString(string: String(sentence[range.upperBound...]), attributes: plain))
        } else {
            text.append(NSAttributedString(string: sentence, attributes: plain))
        }
        sentenceLabel.attributedText = text
        let last = key?.surface ?? ""
        let wordMeaning = key?.brief(glossLanguage)
        layoutMeaningLine()

        // The whole sentence, translated: what is already written in this sentence
        // plus the candidate. The word's meaning stands in until (or unless) the
        // translation arrives; a previous translation stays up meanwhile to avoid flicker.
        var before = Grammar.sentence(before: host?.textBefore ?? "", after: "").text
        let written = composer.preedit
        if composer.isComposing, !written.isEmpty, before.hasSuffix(written) {
            before.removeLast(written.count)
        }
        let whole = before + sentence
        guard translatesSentence else {
            showFallback(word: last, meaning: wordMeaning, showsError: false)
            return
        }
        let language = glossLanguage
        let translator = SentenceTranslator.shared
        if let hit = translator.cached(whole, language) {
            showTranslation(hit)
            return
        }
        if translator.isUnavailable(language) || !showingTranslation {
            showFallback(word: last, meaning: wordMeaning)
        }
        translator.translate(whole, to: language) { [weak self] translation in
            guard let self, self.glossLanguage == language, !self.sentenceLabel.isHidden else { return }
            if let translation { self.showTranslation(translation) } else { self.showFallback(word: last, meaning: wordMeaning) }
        }
    }

    private var showingTranslation = false

    /// The word's meaning, and why the sentence is not translated, if it failed.
    /// "学生: student": the meaning of the key word only, so it says which
    /// word it explains. The app, not the keyboard, tells free users what Pro adds.
    private func showFallback(word: String, meaning wordMeaning: String?, showsError: Bool = true) {
        let font = UIFont.systemFont(ofSize: Self.glossSize)
        let text = NSMutableAttributedString()
        if let wordMeaning, !wordMeaning.isEmpty {
            if !word.isEmpty {
                text.append(NSAttributedString(string: word + ": ", attributes: [
                    .font: UIFont.systemFont(ofSize: Self.glossSize, weight: .semibold), .foregroundColor: UIColor.label]))
            }
            text.append(NSAttributedString(string: wordMeaning, attributes: [.font: font, .foregroundColor: UIColor.secondaryLabel]))
        }
        if showsError, let error = SentenceTranslator.shared.lastError {
            text.append(NSAttributedString(string: "  ⚠︎ " + error, attributes: [
                .font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.systemOrange]))
        }
        glossLabel.attributedText = text
        glossLabel.lineBreakMode = .byTruncatingTail
        showingTranslation = false
        setNeedsLayout()
    }

    private func showTranslation(_ translation: String) {
        glossLabel.attributedText = nil
        glossLabel.font = .systemFont(ofSize: Self.glossSize)
        glossLabel.textColor = .secondaryLabel
        glossLabel.text = keepingEnd(translation)
        glossLabel.lineBreakMode = .byTruncatingTail
        showingTranslation = true
        setNeedsLayout()
    }

    private func setMoreIcon(open: Bool) {
        moreButton.configuration?.image = UIImage(systemName: open ? "chevron.up" : "chevron.down",
                                                  withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))
    }

    /// What goes under a candidate on the bar, as the person chose: its meaning,
    /// its reading or nothing. A candidate in kana needs no kana under it.
    private func hint(_ word: String, reading: String?) -> String? {
        switch candidateHint {
        case .off: return nil
        case .meaning: return shortGloss(word)
        case .reading:
            let kana = word.allSatisfy({ $0.isHiragana || $0.isKatakana })
            if kana { return readingStyle == .romaji ? Romaji.romaji(word) : nil }
            if let reading { return readingStyle.show(reading) }
            let line = dictionary.readingLine(word, style: readingStyle)
            return line.isEmpty ? nil : line.replacingOccurrences(of: " ", with: readingStyle == .kana ? "" : " ")
        }
    }

    /// "。" (or ". ") for a second quick space after a word, as on Apple's
    /// keyboards; nil when this space is just a space.
    private func periodForDoubleSpace() -> String? {
        guard doubleSpacePeriod, Date().timeIntervalSince(lastSpaceAt) < 0.6,
              let before = host?.textBefore, before.hasSuffix(" "),
              let previous = before.dropLast().last, previous.isLetter || previous.isNumber else { return nil }
        return previous.isJapanese && japaneseMarks ? "。" : ". "
    }

    /// A candidate's meaning in a few words, for under it on the bar: the first
    /// sense of its brief, or of its key word's for a phrase the dictionary lacks.
    private func shortGloss(_ word: String) -> String? {
        func first(_ text: String?) -> String? {
            guard let text else { return nil }
            let sense = text.split(whereSeparator: { ";；,，".contains($0) }).first
                .map { $0.trimmingCharacters(in: .whitespaces) }
            return sense?.isEmpty == false ? sense : nil
        }
        if let own = first(dictionary.entry(word)?.brief(glossLanguage)) { return own }
        guard word.count > 1, word.allSatisfy(\.isJapanese) else { return nil }
        return first(keyWord(word)?.brief(glossLanguage))
    }

    private func layoutBar() {
        var x: CGFloat = 2
        for chip in chips.prefix(chipItems.count) {
            let width = chip.preferredWidth
            chip.frame = CGRect(x: x, y: 3, width: width, height: Self.barHeight - 6)
            x += width + 1
        }
        bar.contentSize = CGSize(width: x + 6, height: Self.barHeight)
    }

    @objc private func chipTapped(_ chip: UIButton) {
        if chipItems.indices.contains(chip.tag) { chipItems[chip.tag].action() }
    }

    /// Hold a candidate to look it up without typing it.
    @objc private func chipHeld(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let chip = gesture.view, chipItems.indices.contains(chip.tag) else { return }
        haptics?.impactOccurred()
        panel = .lookup(chipItems[chip.tag].title)
    }

    /// The tiles over the keys; translate's comes and goes with Nihongo Pro.
    private var tileTabs: [StudyPanel.Tab] = []

    private func buildTiles() {
        tileRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        tiles = [:]
        tileTabs = StudyPanel.Tab.visible
        for tab in tileTabs {
            let tile = StudyTile(tab, selected: false)
            tile.addAction(UIAction { [weak self] _ in self?.open(tab) }, for: .touchUpInside)
            tileRow.addArrangedSubview(tile)
            tiles[tab] = tile
        }
    }

    /// Without Nihongo Pro, the last card of Analysis says what translate mode does.
    private func translateHintCards() -> [UIView] {
        guard !NihongoPro.isActive else { return [] }
        let lang = glossLanguage
        let body = NihongoPro.hasLapsed ? NihongoPro.lockedMessage(lang)
            : lang.text("Đổi dòng bạn vừa viết bằng bàn phím của mình sang tiếng Nhật. Có trong Nihongo Pro, nâng cấp trong app Nihongo.",
                        "Turns the line you wrote with your own keyboard into Japanese. Part of Nihongo Pro; upgrade in the Nihongo app.")
        return [Study.card(Study.row([
            Study.icon("translate", color: .systemTeal, size: 24),
            Study.fill(Study.column([Study.label(lang.text("Dịch sang tiếng Nhật", "Translate into Japanese"), size: 16, weight: .semibold, lines: 1),
                                     Study.label(body, size: 13, color: .secondaryLabel, lines: 3)])),
        ], spacing: 10))]
    }

    // MARK: Translate mode

    private func setTranslating(_ on: Bool) {
        if on, panel != nil { panel = nil }
        if on { composer.commit() }
        guard on != translating else { if on { refreshTranslation() }; return }
        translating = on
        if on {
            refreshTranslation()
        } else {
            translateSource = nil
            translation = nil
            translationWaiting = false
            updateBar()
        }
    }

    /// The sentence the cursor is in, before and after it, when it is not
    /// Japanese: written with another keyboard, it can be turned into Japanese in place.
    private var writtenToTranslate: String? { sentenceToTranslate?.text }

    /// That sentence, trimmed, and what it covers in the document: `length`
    /// characters ending `ahead` UTF-16 units after the cursor (spaces between
    /// the sentence and a cursor after it included).
    private var sentenceToTranslate: (text: String, length: Int, ahead: Int)? {
        let before = host?.textBefore ?? "", after = host?.textAfter ?? ""
        guard !before.isEmpty || !after.isEmpty else { return nil }
        let found = Grammar.sentence(before: before, after: after)
        let head = found.text.prefix(found.cursorOffset)
        var tail = found.text.dropFirst(found.cursorOffset)
        while let last = tail.last, last.isWhitespace { tail.removeLast() }
        let start = head.drop { $0.isWhitespace }
        let text = (String(start) + tail).trimmingCharacters(in: .whitespacesAndNewlines)
        guard SentenceTranslator.isWrittenElsewhere(text) else { return nil }
        return (text, start.count + tail.count, tail.utf16.count)
    }

    /// Reads the sentence at the cursor again and asks for its Japanese.
    private func refreshTranslation() {
        guard translating else { return }
        let text = writtenToTranslate
        let unchanged = text == translateSource && (translation?.source == text || translationWaiting)
        translateSource = text
        guard let text, !unchanged else {
            if text == nil { translation = nil; translationWaiting = false }
            updateBar()
            return
        }
        let language = SentenceTranslator.language(of: text) ?? glossLanguage
        translateLanguage = language
        translation = SentenceTranslator.shared.cachedJapanese(text, from: language).map { (text, $0) }
        translationWaiting = translation == nil
        updateBar()
        guard translationWaiting else { return }
        Task { @MainActor [weak self] in
            let japanese = await SentenceTranslator.shared.japaneseNow(text, from: language)
            guard let self, self.translating, self.translateSource == text else { return }
            self.translationWaiting = false
            if let japanese { self.translation = (text, japanese) }
            self.updateBar()
        }
    }

    /// Replaces the sentence at the cursor with its Japanese, if it is still there.
    private func writeTranslation() {
        guard let translation, let host else { return }
        guard let found = sentenceToTranslate, found.text == translation.source else { refreshTranslation(); return }
        // Closed first, so the change below does not look like the user's.
        setTranslating(false)
        if found.ahead > 0 { host.moveCursor(by: found.ahead) }
        for _ in 0..<found.length { host.deleteBackward() }
        host.insertText(translation.japanese)
        KeyboardUsage.record(translation.japanese)
        updateBar()
    }

    /// The translate card: the language and the line, the reading (or why there
    /// is no translation), and the Japanese as the one candidate.
    private func updateTranslateBar() {
        let lang = glossLanguage
        var items: [BarItem] = []
        if let translation, translation.source == translateSource {
            items.append(BarItem(title: translation.japanese, meaning: nil, highlighted: true) { [weak self] in self?.writeTranslation() })
        }
        setChips(items)
        moreButton.isHidden = true
        topArea = .composing
        bar.setContentOffset(.zero, animated: false)
        updateTiles()

        sentenceLabel.isHidden = false
        glossLabel.isHidden = false
        let source = translateSource
        let line = NSMutableAttributedString(string: (source == nil ? lang.label : translateLanguage.label) + " → 日本語   ", attributes: [
            .font: UIFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: UIColor.systemTeal])
        if let source {
            line.append(NSAttributedString(string: source, attributes: [
                .font: UIFont.systemFont(ofSize: Self.sentenceSize), .foregroundColor: UIColor.label]))
        }
        sentenceLabel.attributedText = line

        let small: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: Self.glossSize), .foregroundColor: UIColor.secondaryLabel]
        let warning: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.systemOrange]
        let gloss: NSAttributedString
        if source == nil {
            gloss = NSAttributedString(string: lang.text("Viết một câu bằng bàn phím của bạn, rồi chuyển sang Nihongo và bấm Dịch.",
                                                         "Write a sentence with your own keyboard, then switch to Nihongo and tap Translate."), attributes: small)
        } else if let translation, translation.source == source {
            gloss = NSAttributedString(string: dictionary.readingLine(translation.japanese, style: readingStyle), attributes: small)
        } else if translationWaiting {
            gloss = NSAttributedString(string: "…", attributes: small)
        } else {
            let error = SentenceTranslator.shared.lastJapaneseError
                ?? lang.text("chưa dịch được câu này, thử lại sau", "couldn't translate this sentence; try again later")
            gloss = NSAttributedString(string: "⚠︎ " + error, attributes: warning)
        }
        glossLabel.attributedText = gloss
        glossLabel.lineBreakMode = .byTruncatingTail
        showingTranslation = false
        layoutMeaningLine()
        setNeedsLayout()
    }

    // MARK: Panels

    private func open(_ tab: StudyPanel.Tab) {
        if tab == .translate { setTranslating(true); return }
        if let target = Self.panel(for: tab) { toggle(target) } else { panel = nil }
    }

    /// The panel of a tab; nil is the keys.
    private static func panel(for tab: StudyPanel.Tab) -> Panel? {
        switch tab {
        case .analysis: return .analysis
        case .lookup: return .lookup(nil)
        case .grammar: return .grammar
        case .handwriting: return .handwriting
        case .translate, .keyboard: return nil
        }
    }

    /// Tints the tile of what is on show; the keys have one too.
    private func updateTiles() {
        for (tab, tile) in tiles {
            switch tab {
            case .keyboard: tile.chosen = !translating && (panel == nil || panel == .candidates)
            case .translate: tile.chosen = translating && panel == nil
            default: tile.chosen = Self.panel(for: tab) == panel
            }
        }
    }

    private func toggle(_ target: Panel) {
        if case .lookup = target, case .lookup? = panel { panel = nil; return }
        panel = panel == target ? nil : target
    }

    private func insertFromPanel(_ text: String) {
        output?.insertText(text)
        KeyboardUsage.record(text)
        if panel == .handwriting { handwritingCanvas?.clear(); handwritingResults = [] }
        updateBar()
    }

    private func panelChanged(from old: Panel?) {
        guard panel != old else { return }
        // Opening a tool ends the composition. The candidate list works on it,
        // so closing the list must leave it for the pick or for more typing.
        if let panel, panel != .candidates { composer.commit() }
        panelView?.removeFromSuperview()
        panelView = nil
        studyPanel = nil; handwritingCanvas = nil; candidateList = nil
        handwritingResults = []
        if let panel {
            let view: UIView
            switch panel {
            case .analysis: view = makeStudyPanel(.analysis)
            case .lookup: view = makeStudyPanel(.lookup)
            case .grammar: view = makeStudyPanel(.grammar)
            case .handwriting: view = makeHandwritingPanel()
            case .candidates: view = makeCandidateList()
            }
            if panel != .handwriting, panel != .candidates { view.backgroundColor = Theme.background }
            addSubview(view)
            panelView = view
        }
        keyArea.isHidden = panelView != nil
        if panelView != nil { globeButton.isHidden = true }
        setMoreIcon(open: panel == .candidates)
        bringSubviewToFront(moreButton)
        if let view = panelView, panel?.isStudy == true { bringSubviewToFront(view) }
        refreshPanel()
        updateBar()
        setNeedsLayout()
    }

    private func refreshPanel() {
        switch panel {
        case .lookup(let word)?: refreshLookup(word)
        case .analysis?, .grammar?: refreshReview()
        default: break
        }
    }

    private func makeStudyPanel(_ tab: StudyPanel.Tab) -> UIView {
        let view = StudyPanel(selected: tab)
        view.onSelect = { [weak self] tab in
            if tab == .translate { self?.setTranslating(true) } else { self?.panel = Self.panel(for: tab) }
        }
        studyPanel = view
        return view
    }

    // Candidate list

    private func makeCandidateList() -> UIView {
        let list = CandidateList()
        list.onPick = { [weak self] index in
            guard let self else { return }
            let current = self.currentWords
            guard current.words.indices.contains(index) else { return }
            let word = current.words[index]
            self.panel = nil
            current.pick(index, word)
        }
        candidateList = list
        return list
    }

    // Lookup

    private func refreshLookup(_ word: String?) {
        guard let studyPanel else { return }
        var entries: [NihongoDictionary.Entry] = []
        var heading: String?
        if let word {
            if let entry = dictionary.entry(word) { entries.append(entry) }
            if word.count > 1 {
                entries += dictionary.segment(word, maxWord: word.count - 1).filter { $0.word != word }
            }
        } else if let selected = host?.selectedText, selected.contains(where: \.isJapanese) {
            heading = selected
            entries = dictionary.segment(selected)
        } else {
            let sentence = Grammar.sentence(before: host?.textBefore ?? "", after: "").text
            let recent = String(sentence.suffix(24))
            heading = recent.isEmpty ? nil : recent
            entries = dictionary.segment(recent)
        }
        var seen = Set<String>()
        entries = entries.filter { seen.insert($0.word).inserted }
        var cards: [UIView] = []
        if let heading { cards.append(sentenceLine(heading)) }
        if entries.isEmpty {
            cards.append(hintCard(Loc("Gõ hoặc chọn chữ tiếng Nhật để xem nghĩa. Giữ một gợi ý để tra nó.",
                                    "Type or select Japanese text to see its meaning. Hold a candidate to look it up.")))
        }
        cards += entries.map(entryCard)
        // A word looked up on its own also shows its kanji, one by one.
        if let word, word.count <= 4 {
            cards += word.filter(\.isKanji).compactMap { dictionary.kanji($0) }.map(kanjiCard)
        }
        studyPanel.show(cards)
    }

    private func entryCard(_ entry: NihongoDictionary.Entry) -> UIView {
        let word = Study.label(entry.word, size: 22, weight: .medium, lines: 1)
        word.setContentHuggingPriority(.required, for: .horizontal)
        let reading = Study.fill(Study.label(Self.readingText(entry, style: readingStyle), size: 15, color: Theme.studyBlue, lines: 1))
        let speaker = speakerButton()
        let star = starButton(entry.word)
        var headingViews: [UIView] = [Study.fill(Study.row([word, reading], alignment: .firstBaseline))]
        if let level = dictionary.jlpt(entry.word)?.level, level > 0 {
            headingViews.append(Study.pill("N\(level)", color: .systemIndigo))
        }
        let heading = Study.row(headingViews + [star, speaker])
        var views: [UIView] = [heading]
        if entry.surface != entry.word {
            views.append(Study.label("「\(entry.surface)」 → \(entry.word)", size: 12, color: .tertiaryLabel, lines: 1))
        }
        if let meaning = entry.meaning(glossLanguage) {
            views.append(Study.label(meaning, size: 15, color: .secondaryLabel))
        }
        let column = Study.column(views)
        speaker.addAction(UIAction { [weak self, weak column, weak speaker] _ in
            guard let column, let speaker else { return }
            self?.pronounce(entry.word, button: speaker, in: column)
        }, for: .touchUpInside)
        return Study.card(column)
    }

    /// ☆ keeps the word in My words (the app's dictionary); ★ takes it out again.
    private func starButton(_ word: String) -> UIButton {
        let button = UIButton(type: .system)
        MyWords.shared.reload()
        Self.showStar(button, kept: MyWords.shared.contains(word))
        button.tintColor = Theme.accent
        button.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 4)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.addAction(UIAction { [weak self, weak button] _ in
            self?.haptics?.impactOccurred()
            let kept = MyWords.shared.toggle(word)
            if let button { Self.showStar(button, kept: kept) }
        }, for: .touchUpInside)
        return button
    }

    private static func showStar(_ button: UIButton, kept: Bool) {
        button.setImage(UIImage(systemName: kept ? "star.fill" : "star",
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        button.accessibilityLabel = kept ? Loc("Bỏ khỏi Từ của tôi", "Remove from My words")
                                         : Loc("Lưu vào Từ của tôi", "Save to My words")
    }

    private func speakerButton() -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: "speaker.wave.2.fill",
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
        button.tintColor = Theme.studyBlue
        button.accessibilityLabel = Loc("Phát âm", "Pronounce")
        button.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 2)
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    /// Reads the word aloud. Where the keyboard may not play sound (no Full
    /// Access), the card says how to allow it instead.
    private func pronounce(_ word: String, button: UIButton, in column: UIStackView) {
        haptics?.impactOccurred()
        Pronouncer.shared.speak(word) { [weak button, weak column] ok in
            guard !ok, let button, let column else { return }
            button.setImage(UIImage(systemName: "speaker.slash.fill",
                                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)), for: .normal)
            button.tintColor = .secondaryLabel
            let tag = 0x5EA4
            guard column.viewWithTag(tag) == nil else { return }
            let reason = Loc("cần bật Cho phép truy cập đầy đủ cho bàn phím Nihongo", "turn on Allow Full Access for the Nihongo keyboard")
            let hint = Study.label(reason.prefix(1).uppercased() + reason.dropFirst(), size: 13, color: .secondaryLabel)
            hint.tag = tag
            column.addArrangedSubview(hint)
        }
    }

    /// The reading as the person likes it, with the pitch accent when known:
    /// "たべる ⁽²⁾" says the pitch falls after the second mora; ⁽⁰⁾ is flat.
    static func readingText(_ entry: NihongoDictionary.Entry, style: ReadingStyle) -> String {
        guard let reading = entry.reading else { return "" }
        let shown = reading.components(separatedBy: " / ").map { style.show($0) }.joined(separator: " / ")
        guard let accent = entry.accent?.components(separatedBy: ",").first, !accent.isEmpty else { return shown }
        let superscripts: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵",
                                                    "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹"]
        return shown + " ⁽" + String(accent.compactMap { superscripts[$0] }) + "⁾"
    }

    /// One kanji: its readings (on in katakana, kun in hiragana), strokes, level and meaning.
    private func kanjiCard(_ kanji: NihongoDictionary.Kanji) -> UIView {
        let character = Study.label(kanji.kanji, size: 30, weight: .regular, lines: 1)
        character.setContentHuggingPriority(.required, for: .horizontal)
        var lines: [UIView] = []
        if !kanji.onyomi.isEmpty { lines.append(Study.label("音 " + kanji.onyomi, size: 13, color: Theme.studyBlue, lines: 2)) }
        if !kanji.kunyomi.isEmpty { lines.append(Study.label("訓 " + kanji.kunyomi, size: 13, color: Theme.studyBlue, lines: 2)) }
        if let meaning = kanji.meaning(glossLanguage) { lines.append(Study.label(meaning, size: 13, color: .secondaryLabel, lines: 2)) }
        var facts: [String] = []
        if let strokes = kanji.strokes { facts.append(glossLanguage.text("%1$@ nét", "%1$@ strokes", "\(strokes)")) }
        if let level = kanji.jlpt { facts.append("N\(level)") }
        if !facts.isEmpty { lines.append(Study.label(facts.joined(separator: " · "), size: 11, color: .tertiaryLabel, lines: 1)) }
        return Study.card(Study.row([character, Study.fill(Study.column(lines, spacing: 2))], spacing: 12, alignment: .center))
    }

    private func sentenceLine(_ text: String) -> UIView {
        let label = Study.label(text, size: 14, color: .secondaryLabel, lines: 2)
        let line = UIView()
        Study.pin(label, in: line, inset: UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6))
        return line
    }

    private func hintCard(_ text: String) -> UIView {
        Study.card(Study.label(text, size: 15, color: .secondaryLabel))
    }

    /// One dictionary entry: the word, its reading, and its meaning in one language.
    static func render(_ entry: NihongoDictionary.Entry, language: GlossLanguage) -> NSAttributedString {
        let out = NSMutableAttributedString()
        out.append(NSAttributedString(string: entry.word, attributes: [
            .font: UIFont.systemFont(ofSize: 24, weight: .medium), .foregroundColor: UIColor.label]))
        if let reading = entry.reading {
            out.append(NSAttributedString(string: "  " + reading, attributes: [
                .font: UIFont.systemFont(ofSize: 15), .foregroundColor: Theme.accent]))
        }
        if let meaning = entry.meaning(language) {
            out.append(NSAttributedString(string: "\n" + meaning, attributes: [
                .font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel]))
        }
        out.append(NSAttributedString(string: "\n\n", attributes: [.font: UIFont.systemFont(ofSize: 6)]))
        return out
    }

    // Grammar

    private func refreshReview() {
        guard let studyPanel else { return }
        grammarSentence = Grammar.sentence(before: host?.textBefore ?? "", after: host?.textAfter ?? "")
        grammarFindings = Grammar.shared.review(grammarSentence.text, language: glossLanguage)
        let sentence = grammarSentence.text
        if naturalSentence != sentence { natural = .idle; naturalSentence = sentence }
        let toneNow = ToneCheck.key(sentence, toneAudience, glossLanguage)
        if toneKey != toneNow {
            toneKey = toneNow
            tone = ToneCheck.cached(sentence, audience: toneAudience, language: glossLanguage).map(ToneState.done) ?? .idle
        }
        guard sentence.contains(where: \.isJapanese) else {
            studyPanel.show([hintCard(Loc("Viết một câu tiếng Nhật rồi mở lại để kiểm tra.",
                                        "Write a Japanese sentence, then open this to review it."))]
                + (panel == .analysis ? translateHintCards() : []))
            return
        }
        startModelCheck()
        startSlipCheck()
        if panel == .analysis {
            if case .idle = tone, NaturalPhrasing.isAvailable { startToneCheck(); return }
            if case .idle = natural, NaturalPhrasing.isAvailable { suggestNatural(); return }
            // Built step by step: as one expression it takes the type checker too long.
            var cards: [UIView] = [sentenceLine(sentence), statusCard()]
            cards += slipCards()
            cards += issueCards()
            cards += modelCheckCards()
            if NaturalPhrasing.hasAppleIntelligence { cards.append(toneCard()) }
            cards += naturalCards()
            cards.append(explanationCard())
            cards += translateHintCards()
            studyPanel.show(cards)
        } else {
            let points = grammarFindings.filter { $0.kind == .pattern }.map(patternCard)
            let lang = glossLanguage
            let empty = hintCard(lang.text("Câu này chưa khớp điểm ngữ pháp nào trong danh sách.", "This sentence matches none of the listed grammar points."))
            // The rules' explanations before the model's suggestion, which is often wrong.
            var cards: [UIView] = [sentenceLine(sentence), statusCard()]
            cards += slipCards()
            cards += issueCards()
            cards.append(sentenceLine(lang.text("Giải thích ngữ pháp", "Grammar explained")))
            cards += points.isEmpty ? [empty] : points
            cards += modelCheckCards()
            studyPanel.show(cards)
        }
    }

    /// What the rules found. "No issues" means none of the listed rules matched,
    /// not that the sentence is right. The model only ever adds a suggestion:
    /// it is too often wrong to count as an error.
    private func statusCard() -> UIView {
        let lang = glossLanguage
        var count = grammarFindings.filter { $0.kind == .issue }.count
        var checking = false, modelSuggests = false, modelAgrees = false
        switch slipCheck {
        case .done(let slip): if slip != nil { count += 1 }
        case .loading: checking = true
        case .idle: break
        }
        switch modelCheck {
        case .done(let report): modelSuggests = report.count > 0; modelAgrees = !modelSuggests
        case .loading: checking = true
        case .idle, .failed: break
        }
        let color: UIColor, symbol: String, pill: UIView, subtitle: String
        if count > 0 {
            (color, symbol) = (.systemOrange, "exclamationmark.circle.fill")
            pill = Study.pill(lang.text("%1$@ lỗi", "%1$@ to fix", "\(count)"), color: color)
            subtitle = lang.text("Có chỗ nên xem lại.", "Something to look at.")
        } else if modelSuggests {
            (color, symbol) = (.systemIndigo, "sparkles")
            pill = Study.pill(lang.text("Có gợi ý", "Suggestion"), color: color)
            subtitle = lang.text("Quy tắc không thấy lỗi; xem gợi ý bên dưới.", "No rule matched; see the suggestion below.")
        } else if checking {
            (color, symbol) = (.secondaryLabel, "ellipsis.circle.fill")
            pill = Study.pill(lang.text("Đang kiểm tra", "Checking"), color: color)
            subtitle = lang.text("Không thấy lỗi thường gặp.", "No common mistakes found.")
        } else {
            (color, symbol) = (.systemGreen, "checkmark.circle.fill")
            pill = Study.pill(lang.text("Không thấy lỗi", "No issues found"), symbol: "checkmark", color: color)
            subtitle = modelAgrees ? (lang.text("Quy tắc và Apple Intelligence đều không thấy lỗi.", "Neither the rules nor Apple Intelligence found any."))
                : (lang.text("Chỉ kiểm tra các lỗi thường gặp.", "Only common mistakes were checked."))
        }
        return Study.card(Study.row([
            Study.icon(symbol, color: color, size: 24),
            Study.fill(Study.column([Study.label(lang.text("Kiểm tra ngữ pháp", "Grammar check"), size: 16, weight: .semibold, lines: 1),
                                     Study.label(subtitle, size: 13, color: .secondaryLabel, lines: 2)])),
            pill,
        ], spacing: 10))
    }

    /// A syllable typed one key off (shu for shi), as the first thing to fix.
    private func slipCards() -> [UIView] {
        guard case .done(let found) = slipCheck, let slip = found else { return [] }
        let lang = glossLanguage
        let title = (lang.text("Có thể gõ nhầm: ", "Possible typo: ")) + "\(slip.typed) → \(slip.meant)"
        let corrected = Study.label(slip.corrected, size: 16, weight: .medium, color: Theme.studyBlue)
        return [Study.card(Study.column([
            Study.label(title, size: 15, weight: .semibold),
            Study.suggestion([corrected], highlighted: true, button: Study.actionButton(lang.text("Sửa", "Fix")) { [weak self] in
                self?.replaceSentence(with: slip.corrected)
            }),
        ], spacing: 5))]
    }

    /// Looks for a one-key slip once per sentence, off the main thread: it runs many searches.
    private func startSlipCheck() {
        let sentence = grammarSentence.text
        guard sentence != slipSentence else { return }
        slipSentence = sentence
        slipCheck = .loading
        let dictionary = dictionary
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let slip = dictionary.slip(in: sentence)
            DispatchQueue.main.async {
                guard let self, self.slipSentence == sentence else { return }
                self.slipCheck = .done(slip)
                if self.studyPanel != nil { self.refreshReview() }
            }
        }
    }

    private func issueCards() -> [UIView] {
        let lang = glossLanguage
        return grammarFindings.indices.filter { grammarFindings[$0].kind == .issue }.map { index in
            let finding = grammarFindings[index]
            var views: [UIView] = [
                Study.row([Study.fill(Study.label(finding.title, size: 15, weight: .semibold)), levelLabel(finding)]),
                Study.label(finding.note, size: 13, color: .secondaryLabel),
            ]
            if let fix = finding.fix {
                let change = Study.label("\(finding.matched) → \(fix)", size: 16, weight: .medium, color: Theme.studyBlue)
                views.append(Study.suggestion([change], highlighted: true, button: Study.actionButton(lang.text("Sửa", "Fix")) { [weak self] in
                    self?.applyFinding(at: index)
                }))
            } else {
                views.append(Study.label("「\(finding.matched)」", size: 13, color: .secondaryLabel))
            }
            return Study.card(Study.column(views, spacing: 5))
        }
    }

    private func levelLabel(_ finding: Grammar.Finding) -> UILabel {
        let label = Study.label(finding.levelName, size: 11, color: .secondaryLabel, lines: 1)
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        return label
    }

    private func patternCard(_ finding: Grammar.Finding) -> UIView {
        Study.card(Study.column([
            Study.row([Study.icon("book.fill", color: .systemBlue, size: 13),
                       Study.fill(Study.label(finding.title, size: 15, weight: .semibold)), levelLabel(finding)]),
            Study.label(finding.note, size: 13, color: .secondaryLabel),
        ], spacing: 4))
    }

    /// What Apple's on-device model found, below the rules' findings. Nothing
    /// at all when it found nothing or could not run.
    private func modelCheckCards() -> [UIView] {
        let lang = glossLanguage
        let title = Study.row([Study.icon("sparkles", color: .systemIndigo, size: 16),
                               Study.fill(Study.label("Apple Intelligence", size: 15, weight: .semibold, lines: 1))], spacing: 8)
        switch modelCheck {
        case .idle, .failed:
            return []
        case .loading:
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            return [Study.card(Study.column([
                title,
                Study.row([spinner, Study.fill(Study.label(lang.text("Đang kiểm tra thêm…", "Taking a closer look…"), size: 13, color: .secondaryLabel))]),
            ], spacing: 6))]
        case .done(let report):
            guard report.count > 0 else { return [] }
            var views: [UIView] = [title, Study.label(lang.text("Gợi ý của mô hình, có thể sai. Hãy tự kiểm tra lại.", "A suggestion from the model. It can be wrong, so check it yourself."),
                                                      size: 12, color: .secondaryLabel)]
            for problem in report.problems {
                if !problem.quote.isEmpty || !problem.correction.isEmpty {
                    views.append(Study.label("\(problem.quote) → \(problem.correction)", size: 15, weight: .medium, color: Theme.studyBlue))
                }
                views.append(Study.label(problem.explanation, size: 13, color: .secondaryLabel))
            }
            if let corrected = report.corrected {
                // To read only: its fixes are too often wrong to apply with one tap.
                views.append(Study.label("→ " + corrected, size: 17))
            }
            return [Study.card(Study.column(views, spacing: 6))]
        }
    }

    /// Runs the model once per sentence. A slow model must not leave the
    /// spinner up for good, so after `modelCheckPatience` the card stands
    /// aside; an answer that still arrives is shown and cached.
    private func startModelCheck() {
        let sentence = grammarSentence.text, language = glossLanguage
        let key = GrammarCheck.key(sentence, language)
        guard key != modelCheckKey else { return }
        modelCheckKey = key
        if let report = GrammarCheck.cached(sentence, language: language) {
            modelCheck = .done(report)
        } else if NaturalPhrasing.isAvailable {
            modelCheck = .loading
            Task { @MainActor [weak self] in
                let dictionary = self?.dictionary
                let report = await GrammarCheck.check(sentence, language: language)
                guard let self, self.modelCheckKey == key else { return }
                self.modelCheck = report.map(ModelCheckState.done) ?? .failed
                self.refreshReview()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.modelCheckPatience) { [weak self] in
                guard let self, self.modelCheckKey == key, case .loading = self.modelCheck else { return }
                self.modelCheck = .failed
                self.refreshReview()
            }
        } else {
            modelCheck = .failed
        }
    }

    // Tone

    /// How the sentence sounds to the chosen reader, from Apple Intelligence,
    /// with a politer sentence. It runs by itself when Analyse opens and when
    /// the reader changes; the reader picked is kept for next time.
    private func toneCard() -> UIView {
        let lang = glossLanguage, language = glossLanguage
        var header: [UIView] = [
            Study.icon("bubble.left.and.text.bubble.right", color: .systemTeal, size: 16),
            Study.fill(Study.label(lang.text("Lịch sự và kính ngữ", "Politeness and keigo"), size: 16, weight: .semibold, lines: 1)),
        ]
        if case .done(let verdict) = tone {
            if verdict.suits {
                header.append(Study.pill(lang.text("Phù hợp", "Suits them"), symbol: "checkmark", color: .systemGreen))
            } else {
                let level = verdict.level
                header.append(Study.pill(level.title(language),
                                         color: level == .rude ? .systemRed : level < .neutral ? .systemOrange : .systemIndigo))
            }
        }
        var views: [UIView] = [Study.row(header, spacing: 8)]
        guard NaturalPhrasing.isAvailable else {
            views.append(Study.label(NaturalPhrasing.unavailableReason(language) ?? "", size: 13, color: .secondaryLabel))
            return Study.card(Study.column(views, spacing: 6))
        }

        let audiences = ToneAudience.allCases
        let picker = UISegmentedControl(items: audiences.map { $0.title(language) })
        picker.selectedSegmentIndex = audiences.firstIndex(of: toneAudience) ?? 0
        picker.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 12, weight: .medium)], for: .normal)
        picker.addAction(UIAction { [weak self] action in
            guard let self, let picker = action.sender as? UISegmentedControl,
                  audiences.indices.contains(picker.selectedSegmentIndex) else { return }
            self.toneAudience = audiences[picker.selectedSegmentIndex]
            ToneAudience.saved = self.toneAudience
            self.refreshReview()
        }, for: .valueChanged)
        views.append(Study.label(lang.text("Viết cho", "Writing to"), size: 12, color: .secondaryLabel, lines: 1))
        views.append(picker)

        views += toneModelViews()
        return Study.card(Study.column(views, spacing: 6))
    }

    /// Apple Intelligence's part of the tone card, once it can run.
    private func toneModelViews() -> [UIView] {
        let lang = glossLanguage
        let title = Study.row([Study.icon("sparkles", color: .systemIndigo, size: 13),
                               Study.fill(Study.label("Apple Intelligence", size: 13, weight: .semibold, lines: 1))], spacing: 6)
        switch tone {
        case .idle, .loading:
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            return [title, Study.row([spinner, Study.fill(Study.label(lang.text("Đang nghe thử…", "Listening to it…"), size: 13, color: .secondaryLabel))])]
        case .failed(let message):
            let note = Study.label(message, size: 13, color: .secondaryLabel)
            return [Study.suggestion([title, note], highlighted: false, button: Study.actionButton(lang.text("Thử lại", "Retry")) { [weak self] in
                self?.startToneCheck()
            })]
        case .done(let verdict):
            var views: [UIView] = [title]
            if !verdict.explanation.isEmpty {
                views.append(Study.label(verdict.explanation, size: 13, color: .secondaryLabel))
            }
            if let politer = verdict.politer {
                var text: [UIView] = [Study.label(politer, size: 17)]
                if let translation = translation(of: politer) {
                    text.append(Study.label("= " + translation, size: 13, color: .label))
                }
                views.append(Study.suggestion(text, highlighted: true, button: Study.actionButton(lang.text("Dùng", "Use")) { [weak self] in
                    self?.replaceSentence(with: politer)
                }))
            } else if verdict.suits {
                views.append(Study.label(lang.text("Câu này hợp với người nhận.", "This suits the person you are writing to."),
                                         size: 13, color: .secondaryLabel))
            }
            views.append(Study.label(lang.text("Gợi ý của mô hình, có thể sai.", "A suggestion from the model. It can be wrong."),
                                     size: 11, color: .tertiaryLabel))
            return views
        }
    }

    /// Asks the model about the sentence for the chosen reader. A slow answer
    /// must not leave the spinner up for good; one that still arrives is cached.
    private func startToneCheck() {
        let sentence = grammarSentence.text, audience = toneAudience, language = glossLanguage
        let key = ToneCheck.key(sentence, audience, language)
        toneKey = key
        tone = .loading
        refreshReview()
        Task { @MainActor [weak self] in
            let result = await ToneCheck.check(sentence, audience: audience, language: language)
            guard let self, self.toneKey == key else { return }
            switch result {
            case .success(let verdict): self.tone = .done(verdict)
            case .failure(.unavailable(let message)), .failure(.failed(let message)): self.tone = .failed(message)
            }
            if self.studyPanel != nil { self.refreshReview() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tonePatience) { [weak self] in
            guard let self, self.toneKey == key, case .loading = self.tone else { return }
            self.tone = .failed(language.text("Apple Intelligence trả lời quá lâu. Thử lại sau.", "Apple Intelligence took too long. Try again later."))
            if self.studyPanel != nil { self.refreshReview() }
        }
    }

    /// One more natural rewrite from Apple's on-device model; none when the
    /// model gave the sentence back as it was.
    private func naturalCards() -> [UIView] {
        if case .done(let suggestion) = natural, suggestion.isUnchanged { return [] }
        return [naturalCard()]
    }

    private func naturalCard() -> UIView {
        let lang = glossLanguage
        let title = Study.row([Study.icon("sparkles", color: .systemIndigo, size: 16),
                               Study.fill(Study.label(lang.text("Cách nói tự nhiên hơn", "A more natural way to say it"), size: 16, weight: .semibold, lines: 1))], spacing: 8)
        var views: [UIView] = [title]
        switch natural {
        case .idle:
            views.append(Study.label(NaturalPhrasing.unavailableReason(glossLanguage) ?? "", size: 13, color: .secondaryLabel))
        case .loading:
            let spinner = UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            views.append(Study.row([spinner, Study.fill(Study.label(lang.text("Đang nghĩ…", "Thinking…"), size: 13, color: .secondaryLabel))]))
        case .failed(let message):
            views.append(Study.label(message, size: 13, color: .secondaryLabel))
        case .done(let suggestion):
            let inUse = NaturalPhrasing.sameWords(suggestion.sentence, grammarSentence.text)
            var text: [UIView] = [Study.label(suggestion.sentence, size: 17)]
            if let translation = translation(of: suggestion.sentence) {
                text.append(Study.label("= " + translation, size: 13, color: .label))
            }
            if !suggestion.note.isEmpty { text.append(Study.label(suggestion.note, size: 12, color: .secondaryLabel)) }
            let button = Study.actionButton(inUse ? (lang.text("Đang dùng", "In use")) : (lang.text("Dùng", "Use")), enabled: !inUse) { [weak self] in
                self?.replaceSentence(with: suggestion.sentence)
            }
            views.append(Study.suggestion(text, highlighted: true, button: button))
        }
        return Study.card(Study.column(views, spacing: 6))
    }

    /// A suggested sentence's translation, once there is one; asks for it
    /// (once per sentence) and redraws the review when it arrives.
    private var naturalTranslationsAsked: Set<String> = []
    private func translation(of sentence: String) -> String? {
        let language = glossLanguage, translator = SentenceTranslator.shared
        if let hit = translator.cached(sentence, language) { return hit }
        guard naturalTranslationsAsked.insert(language.rawValue + "|" + sentence).inserted else { return nil }
        if naturalTranslationsAsked.count > 100 { naturalTranslationsAsked.removeAll() }
        Task { @MainActor [weak self] in
            guard await translator.translateNow(sentence, to: language) != nil,
                  let self, self.studyPanel != nil, self.panel == .analysis else { return }
            self.refreshReview()
        }
        return nil
    }

    /// The sentence taken apart: its words, each a tap from its meaning, then its translation.
    private func explanationCard() -> UIView {
        let lang = glossLanguage
        let sentence = grammarSentence.text
        var seenWord = false
        var pieces: [UIView] = []
        for entry in dictionary.segment(sentence) {
            if seenWord { pieces.append(Study.label("+", size: 14, color: .secondaryLabel)) }
            seenWord = true
            pieces.append(Study.wordChip(entry.surface) { [weak self] in self?.panel = .lookup(entry.word) })
        }
        var views: [UIView] = [
            Study.row([Study.icon("lightbulb", color: .systemYellow, size: 16),
                       Study.fill(Study.label(lang.text("Giải thích", "Explanation"), size: 15, weight: .semibold, lines: 1)),
                       Study.icon("chevron.right", color: .tertiaryLabel, size: 12)]),
        ]
        if !pieces.isEmpty { views.append(FlowView(pieces)) }
        let language = glossLanguage
        let translator = SentenceTranslator.shared
        if let translation = translator.cached(sentence, language) {
            views.append(Study.label("= " + translation, size: 14, color: .secondaryLabel))
        } else if !translator.isUnavailable(language) {
            translator.translate(sentence, to: language) { [weak self] translation in
                guard translation != nil, let self, self.panel == .analysis, self.grammarSentence.text == sentence else { return }
                self.refreshReview()
            }
        }
        let card = Study.card(Study.column(views, spacing: 6))
        let open = UITapGestureRecognizer(target: self, action: #selector(openLookup))
        card.addGestureRecognizer(open)
        return card
    }

    @objc private func openLookup() { panel = .lookup(grammarSentence.text) }

    private func suggestNatural() {
        let sentence = grammarSentence.text
        natural = .loading
        refreshReview()
        let language = glossLanguage
        Task { @MainActor [weak self] in
            let dictionary = self?.dictionary
            let result = await NaturalPhrasing.suggest(for: sentence, language: language) { dictionary?.words(in: $0) ?? [] }
            guard let self, self.naturalSentence == sentence else { return }
            switch result {
            case .success(let suggestion?): self.natural = .done(suggestion)
            case .success(nil): self.natural = .failed(language.text("Không có gợi ý.", "No suggestion."))
            case .failure(.unavailable(let reason)), .failure(.failed(let reason)): self.natural = .failed(reason)
            }
            self.refreshReview()
        }
    }

    /// Replace the whole sentence around the cursor with `replacement`.
    private func replaceSentence(with replacement: String) {
        guard let host else { return }
        let text = grammarSentence.text
        let cursor = text.index(text.startIndex, offsetBy: grammarSentence.cursorOffset)
        host.moveCursor(by: text[cursor...].utf16.count)
        for _ in text { host.deleteBackward() }
        host.insertText(replacement)
        // Keep the suggestion up: the one just used is now the sentence.
        naturalSentence = replacement
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.refreshReview() }
    }

    static func render(_ findings: [Grammar.Finding], sentence: String, language: GlossLanguage,
                       slip: NihongoDictionary.Slip? = nil) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let small = UIFont.systemFont(ofSize: 13)
        if sentence.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append(NSAttributedString(string: language.text("Viết một câu tiếng Nhật rồi mở lại để kiểm tra ngữ pháp.", "Write a Japanese sentence, then open this to review its grammar."),
                attributes: [.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.secondaryLabel]))
            return out
        }
        out.append(NSAttributedString(string: sentence + "\n", attributes: [.font: UIFont.systemFont(ofSize: 18)]))
        let issues = findings.filter { $0.kind == .issue }
        if issues.isEmpty && slip == nil {
            out.append(NSAttributedString(string: (language.text("✓ Không thấy lỗi thường gặp", "✓ No common mistakes found")) + "\n",
                                          attributes: [.font: small, .foregroundColor: UIColor.systemGreen]))
        }
        for (index, finding) in findings.enumerated() {
            let isIssue = finding.kind == .issue
            out.append(NSAttributedString(string: "\n"))
            let symbol = UIImage(systemName: isIssue ? "exclamationmark.triangle.fill" : "book.fill")?
                .withTintColor(isIssue ? .systemOrange : .systemBlue, renderingMode: .alwaysOriginal)
            if let symbol {
                let attachment = NSTextAttachment(image: symbol)
                attachment.bounds = CGRect(x: 0, y: -2, width: 15, height: 14)
                out.append(NSAttributedString(attachment: attachment))
                out.append(NSAttributedString(string: " "))
            }
            out.append(NSAttributedString(string: finding.title, attributes: [
                .font: UIFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.label]))
            out.append(NSAttributedString(string: "  " + finding.levelName, attributes: [
                .font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.secondaryLabel]))
            out.append(NSAttributedString(string: "\n" + finding.note + "\n", attributes: [
                .font: small, .foregroundColor: UIColor.secondaryLabel]))
            if isIssue, let fix = finding.fix, let url = URL(string: "nihongo-fix://\(index)") {
                out.append(NSAttributedString(string: "\(finding.matched) → \(fix)", attributes: [
                    .font: UIFont.systemFont(ofSize: 15, weight: .medium), .link: url]))
                out.append(NSAttributedString(string: language.text("  chạm để sửa\n", "  tap to fix\n"),
                                              attributes: [.font: UIFont.systemFont(ofSize: 11), .foregroundColor: UIColor.tertiaryLabel]))
            } else if isIssue {
                out.append(NSAttributedString(string: "「\(finding.matched)」\n", attributes: [.font: small, .foregroundColor: UIColor.secondaryLabel]))
            }
        }
        return out
    }

    private func applyFinding(at index: Int) {
        if grammarFindings.indices.contains(index) { apply(grammarFindings[index]) }
    }

    /// Replace a finding's text in the host. The cursor moves to the end of the
    /// match, the match is rewritten, and the cursor returns where it was.
    private func apply(_ finding: Grammar.Finding) {
        guard let fix = finding.fix, let host else { return }
        let text = grammarSentence.text
        let cursor = text.utf16.distance(from: text.startIndex, to: text.index(text.startIndex, offsetBy: grammarSentence.cursorOffset))
        let end = text.utf16.distance(from: text.startIndex, to: finding.range.upperBound)
        let delta = end - cursor
        host.moveCursor(by: delta)
        for _ in finding.matched { host.deleteBackward() }
        host.insertText(fix)
        if delta < 0 { host.moveCursor(by: -delta) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.refreshReview() }
    }

    // Handwriting

    static func panelKey(symbol: String, label: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
        button.tintColor = .label
        button.accessibilityLabel = label
        button.backgroundColor = Theme.specialKey
        button.layer.cornerRadius = 10
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func makeHandwritingPanel() -> UIView {
        let canvas = HandwritingCanvas()
        canvas.onStrokesChanged = { [weak self] strokes in self?.recognize(strokes) }
        handwritingCanvas = canvas
        let lang = glossLanguage
        let side = UIStackView(arrangedSubviews: [
            Self.panelKey(symbol: "arrow.uturn.backward", label: lang.text("Hoàn tác", "Undo")) { [weak self] in self?.handwritingCanvas?.undo() },
            Self.panelKey(symbol: "trash", label: lang.text("Xoá hết", "Clear")) { [weak self] in self?.handwritingCanvas?.clear() },
            Self.panelKey(symbol: "delete.left", label: lang.text("Xoá", "Delete")) { [weak self] in self?.output?.deleteBackward(); self?.updateBar() },
            Self.panelKey(symbol: "keyboard", label: lang.text("Bàn phím", "Keyboard")) { [weak self] in self?.panel = nil },
        ])
        side.axis = .vertical
        side.distribution = .fillEqually
        side.spacing = 6
        let body = UIView()
        for view in [canvas, side] as [UIView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            body.addSubview(view)
        }
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: body.leadingAnchor, constant: 8),
            canvas.topAnchor.constraint(equalTo: body.topAnchor, constant: 6),
            canvas.bottomAnchor.constraint(equalTo: body.bottomAnchor, constant: -8),
            side.leadingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: 8),
            side.trailingAnchor.constraint(equalTo: body.trailingAnchor, constant: -8),
            side.topAnchor.constraint(equalTo: canvas.topAnchor),
            side.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
            side.widthAnchor.constraint(equalToConstant: 64),
        ])
        return body
    }

    /// Matching takes a few tens of milliseconds, so it runs off the main thread;
    /// only the newest drawing's result is shown.
    private func recognize(_ strokes: [[CGPoint]]) {
        recognition += 1
        let ticket = recognition
        guard !strokes.isEmpty else { handwritingResults = []; updateBar(); return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = HandwritingRecognizer.shared.recognize(strokes)
            DispatchQueue.main.async {
                guard let self, ticket == self.recognition, self.panel == .handwriting else { return }
                self.handwritingResults = results
                self.updateBar()
            }
        }
    }
}

/// A key: a rounded cap with a soft shadow, showing text or an SF Symbol.
final class KeyCap: UIView {
    private static let corner: CGFloat = 8.5
    private let label = UILabel()
    private let icon = UIImageView()
    /// A flick key's other kana, small at its left, top, right and bottom edges.
    private let hints = (0..<4).map { _ in UILabel() }
    var color: UIColor = Theme.key { didSet { updateColor() } }
    var textColor: UIColor = .label { didSet { label.textColor = textColor; icon.tintColor = textColor } }
    var isPressed = false { didSet { updateColor() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.corner
        layer.cornerCurve = .continuous
        label.textAlignment = .center
        icon.contentMode = .center
        addSubview(label)
        addSubview(icon)
        for hint in hints {
            hint.font = .systemFont(ofSize: 9)
            hint.textColor = .secondaryLabel
            hint.textAlignment = .center
            hint.isHidden = true
            addSubview(hint)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// A flick key: its kana in the middle, the four flicks around it.
    func setFlick(_ options: [String]) {
        setText(options.first ?? "", size: 22 * textScale, scaled: false)
        for (hint, text) in zip(hints, options.dropFirst()) {
            hint.text = text
            hint.isHidden = text.isEmpty
        }
        setNeedsLayout()
    }

    /// Sizes from the keyboard's metrics: corner, text scale and symbol size.
    func apply(_ metrics: NihongoKeyboardView.Metrics) {
        layer.cornerRadius = metrics.corner
        textScale = metrics.textScale
        symbolSize = metrics.symbolSize
    }

    private var textScale: CGFloat = 1
    private var symbolSize: CGFloat = 17

    func setText(_ text: String, size: CGFloat, scaled: Bool = true) {
        let size = scaled ? size * textScale : size
        label.text = text
        label.font = .systemFont(ofSize: size, weight: size >= 20 ? .regular : .medium)
        label.isHidden = false
        icon.isHidden = true
        hints.forEach { $0.isHidden = true }
    }

    func setSymbol(_ name: String) {
        icon.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: symbolSize, weight: .regular))
        icon.isHidden = false
        label.isHidden = true
        hints.forEach { $0.isHidden = true }
    }

    private func updateColor() {
        layer.backgroundColor = (isPressed ? Theme.pressed : color).resolvedColor(with: traitCollection).cgColor
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateColor()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        icon.frame = bounds
        let side: CGFloat = 14, inset: CGFloat = 2
        hints[0].frame = CGRect(x: inset, y: (bounds.height - side) / 2, width: side, height: side)
        hints[1].frame = CGRect(x: (bounds.width - side) / 2, y: inset - 1, width: side, height: side)
        hints[2].frame = CGRect(x: bounds.width - side - inset, y: (bounds.height - side) / 2, width: side, height: side)
        hints[3].frame = CGRect(x: (bounds.width - side) / 2, y: bounds.height - side - inset + 1, width: side, height: side)
    }
}

/// The flick guide: while a flick key is held, its kana in a cross over the key,
/// the one the finger points at highlighted, so the pad can be learned by watching.
final class FlickGuide: UIView {
    private let cells = (0..<5).map { _ in UILabel() }
    private var options: [String] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for cell in cells {
            cell.textAlignment = .center
            cell.layer.cornerRadius = 9
            cell.layer.cornerCurve = .continuous
            cell.layer.masksToBounds = true
            addSubview(cell)
        }
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.18
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Lays the cross out around `key` (in the keyboard's coordinates), kept inside `limits`.
    func show(_ options: [String], around key: CGRect, metrics: NihongoKeyboardView.Metrics, in limits: CGRect) {
        self.options = options
        let w = key.width, h = key.height
        var area = CGRect(x: key.minX - w, y: key.minY - h, width: w * 3, height: h * 3)
        area.origin.x = min(max(area.minX, limits.minX), limits.maxX - area.width)
        area.origin.y = min(max(area.minY, limits.minY), limits.maxY - area.height)
        frame = area
        let center = CGPoint(x: key.midX - area.minX, y: key.midY - area.minY)
        let offsets = [CGPoint.zero, CGPoint(x: -w, y: 0), CGPoint(x: 0, y: -h), CGPoint(x: w, y: 0), CGPoint(x: 0, y: h)]
        for (i, cell) in cells.enumerated() {
            let text = i < options.count ? options[i] : ""
            cell.text = text
            cell.isHidden = text.isEmpty
            cell.font = .systemFont(ofSize: 24 * metrics.textScale)
            cell.frame = CGRect(x: center.x + offsets[i].x - w / 2, y: center.y + offsets[i].y - h / 2, width: w, height: h)
                .insetBy(dx: 1, dy: 1)
        }
        choose(0)
        isHidden = false
    }

    /// Highlights the kana a flick in `direction` would type (0 is a tap).
    func choose(_ direction: Int) {
        for (i, cell) in cells.enumerated() {
            let chosen = i == direction
            cell.backgroundColor = chosen ? Theme.studyBlue : Theme.key
            cell.textColor = chosen ? .white : .label
        }
    }
}

/// A candidate on the bar. The highlighted one (what space types) is a blue pill;
/// a thin line sets the others apart.
final class CandidateChip: UIButton {
    private let word = UILabel()
    private let meaning = UILabel()
    private let divider = UIView()
    private var pill = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        layer.cornerCurve = .continuous
        word.textAlignment = .center
        word.isUserInteractionEnabled = false
        meaning.textAlignment = .center
        meaning.font = .systemFont(ofSize: 10)
        meaning.textColor = .secondaryLabel
        meaning.lineBreakMode = .byTruncatingTail
        meaning.isUserInteractionEnabled = false
        divider.backgroundColor = .separator
        divider.isUserInteractionEnabled = false
        addSubview(word)
        addSubview(meaning)
        addSubview(divider)
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(title: String, meaning gloss: String?, highlighted: Bool, divider showsDivider: Bool) {
        pill = highlighted
        word.text = title
        meaning.text = gloss
        meaning.isHidden = gloss?.isEmpty != false
        word.font = .systemFont(ofSize: 17, weight: highlighted ? .semibold : .regular)
        word.textColor = highlighted ? Theme.studyBlue : .label
        divider.isHidden = !showsDivider
        updateBackground()
        setNeedsLayout()
    }

    /// Wide enough for the word; a meaning may widen it up to a point, then is cut.
    var preferredWidth: CGFloat {
        let gloss = meaning.isHidden ? 0 : min(meaning.intrinsicContentSize.width, Self.meaningWidth)
        return max(word.intrinsicContentSize.width, gloss, 20) + 22
    }

    private static let meaningWidth: CGFloat = 64

    override var isHighlighted: Bool { didSet { updateBackground() } }

    private func updateBackground() {
        backgroundColor = isHighlighted ? Theme.pressed : pill ? Theme.selectedTile : .clear
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if meaning.isHidden {
            word.frame = bounds
        } else {
            let wordHeight = word.font.lineHeight, glossHeight = meaning.font.lineHeight
            let top = (bounds.height - wordHeight - glossHeight) / 2
            word.frame = CGRect(x: 0, y: top, width: bounds.width, height: wordHeight)
            meaning.frame = CGRect(x: 6, y: top + wordHeight - 1, width: bounds.width - 12, height: glossHeight)
        }
        divider.frame = CGRect(x: bounds.width - 0.5, y: (bounds.height - 16) / 2, width: 0.5, height: 16)
    }
}

/// The expanded candidates, as cards: each with its reading and either its meaning
/// or, for a sentence when Apple Intelligence is on, a translation of all of it.
final class CandidateList: UIView, UITableViewDataSource, UITableViewDelegate {
    private struct Row {
        var word: String
        var reading: String?
        var meaning: String?
        /// No dictionary entry: the model can translate it as a whole.
        var isSentence: Bool
        /// Sentences and words of two or more characters get a translation line.
        var translates: Bool { isSentence || word.count >= 2 }
    }

    var onPick: ((Int) -> Void)?
    private let table = UITableView(frame: .zero, style: .plain)
    private let translator = CandidateTranslator.shared
    private var rows: [Row] = []
    private var highlightFirst = false
    private var language = GlossLanguage.current

    override init(frame: CGRect) {
        super.init(frame: frame)
        table.dataSource = self
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 72
        table.showsVerticalScrollIndicator = false
        table.register(CandidateCell.self, forCellReuseIdentifier: "c")
        table.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        if #available(iOS 26.0, *) {
            for edge in [table.topEdgeEffect, table.bottomEdgeEffect, table.leftEdgeEffect, table.rightEdgeEffect] {
                edge.isHidden = true
            }
        }
        addSubview(table)
        translator.onTranslated = { [weak self] word in self?.translated(word) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func willMove(toSuperview newSuperview: UIView?) {
        super.willMove(toSuperview: newSuperview)
        if newSuperview == nil { translator.clearQueue() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        table.frame = bounds
    }

    /// `notes` go before a candidate's reading (a slip fix: "typo ky → ku?").
    /// `readings` are the kana each candidate stands for, where known.
    func reload(words: [String], readings: [String?] = [], highlightFirst: Bool, language: GlossLanguage,
                notes: [String: String] = [:]) {
        let dictionary = NihongoDictionary.shared
        let style = KeyboardSettings.readingStyle
        translator.clearQueue()
        rows = words.prefix(60).enumerated().map { index, word in
            let known = readings.indices.contains(index) ? readings[index] : nil
            var row = Self.row(word, reading: known, dictionary, language, style)
            if let note = notes[word] { row.reading = row.reading.map { note + " · " + $0 } ?? note }
            return row
        }
        self.highlightFirst = highlightFirst
        self.language = language
        table.reloadData()
    }

    private static func row(_ word: String, reading: String?, _ dictionary: NihongoDictionary,
                            _ language: GlossLanguage, _ style: ReadingStyle) -> Row {
        let isKana = word.allSatisfy { $0.isHiragana || $0.isKatakana }
        let shown: String? = isKana ? (style == .romaji ? Romaji.romaji(word) : nil) : reading.map(style.show)
        if let entry = dictionary.entry(word) {
            return Row(word: word, reading: shown ?? entry.reading.map(style.show), meaning: entry.meaning(language), isSentence: false)
        }
        // A sentence candidate has no entry; start with the meaning of its words.
        let parts = dictionary.segment(word)
        let meaning = parts.compactMap { $0.brief(language) }.joined(separator: " · ")
        let line = dictionary.readingLine(word, style: style)
        return Row(word: word, reading: shown ?? (line.isEmpty ? nil : line), meaning: meaning, isSentence: true)
    }

    private func translated(_ word: String) {
        guard let index = rows.firstIndex(where: { $0.word == word }) else { return }
        let path = IndexPath(row: index, section: 0)
        guard table.indexPathsForVisibleRows?.contains(path) == true else { return }
        table.reloadRows(at: [path], with: .none)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { rows.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "c", for: indexPath) as! CandidateCell
        let row = rows[indexPath.row]
        let translation = row.translates ? translator.cached(row.word, language) : nil
        // A dictionary word keeps its own senses after the translation.
        let meaning = translation.map { text in
            row.isSentence || row.meaning?.isEmpty != false ? text : text + " · " + row.meaning!
        } ?? row.meaning
        cell.set(word: row.word, reading: row.reading, meaning: meaning,
                 translated: translation != nil, first: indexPath.row == 0 && highlightFirst)
        return cell
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard rows.indices.contains(indexPath.row), rows[indexPath.row].translates else { return }
        translator.request(rows[indexPath.row].word, language)
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        onPick?(indexPath.row)
    }
}

/// A candidate as a card. The first one, which space would type, is tinted.
final class CandidateCell: UITableViewCell {
    private let card = UIView()
    private let word = UILabel()
    private let readingLabel = UILabel()
    private let meaning = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        card.layer.cornerRadius = 14
        card.layer.cornerCurve = .continuous
        word.numberOfLines = 0
        readingLabel.numberOfLines = 0
        readingLabel.font = .systemFont(ofSize: 12)
        readingLabel.textColor = .secondaryLabel
        meaning.numberOfLines = 2
        let stack = Study.column([word, readingLabel, meaning], spacing: 2)
        stack.setCustomSpacing(4, after: readingLabel)
        Study.pin(stack, in: card, inset: UIEdgeInsets(top: 9, left: 12, bottom: 10, right: 12))
        Study.pin(card, in: contentView, inset: UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8))
    }

    required init?(coder: NSCoder) { fatalError() }

    func set(word text: String, reading: String?, meaning gloss: String?, translated: Bool, first: Bool) {
        word.text = text
        word.font = .systemFont(ofSize: 20, weight: first ? .semibold : .regular)
        word.textColor = first ? Theme.studyBlue : .label
        readingLabel.text = reading
        readingLabel.isHidden = reading == nil
        meaning.isHidden = gloss?.isEmpty != false
        let color: UIColor = translated ? .label : .secondaryLabel
        let line = NSMutableAttributedString()
        // Marks a translation, as against dictionary meanings.
        if translated, let spark = UIImage(systemName: "translate")?.withTintColor(.systemIndigo, renderingMode: .alwaysOriginal) {
            let attachment = NSTextAttachment(image: spark)
            attachment.bounds = CGRect(x: 0, y: -1, width: 13, height: 13)
            line.append(NSAttributedString(attachment: attachment))
            line.append(NSAttributedString(string: " "))
        }
        line.append(NSAttributedString(string: gloss ?? "", attributes: [.font: UIFont.systemFont(ofSize: 14), .foregroundColor: color]))
        meaning.attributedText = line
        card.backgroundColor = first ? Theme.selectedTile : Theme.card
    }

    override func setHighlighted(_ highlighted: Bool, animated: Bool) {
        super.setHighlighted(highlighted, animated: animated)
        card.alpha = highlighted ? 0.55 : 1
    }
}

/// Draws strokes with a finger and reports them after each one is finished.
final class HandwritingCanvas: UIView {
    var onStrokesChanged: (([[CGPoint]]) -> Void)?
    private(set) var strokes: [[CGPoint]] = []
    private var current: [CGPoint] = []
    private let shape = CAShapeLayer()
    private let guide = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Theme.key
        layer.cornerRadius = 12
        layer.cornerCurve = .continuous
        guide.fillColor = nil
        guide.lineWidth = 1
        guide.lineDashPattern = [4, 4]
        layer.addSublayer(guide)
        shape.fillColor = nil
        shape.lineWidth = 6
        shape.lineCap = .round
        shape.lineJoin = .round
        layer.addSublayer(shape)
        isMultipleTouchEnabled = false
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        shape.frame = bounds
        guide.frame = bounds
        // A faint cross, as on kanji practice paper.
        let path = UIBezierPath()
        path.move(to: CGPoint(x: bounds.midX, y: 8)); path.addLine(to: CGPoint(x: bounds.midX, y: bounds.maxY - 8))
        path.move(to: CGPoint(x: 8, y: bounds.midY)); path.addLine(to: CGPoint(x: bounds.maxX - 8, y: bounds.midY))
        guide.path = path.cgPath
        redraw()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        redraw()
    }

    func clear() { strokes = []; current = []; redraw(); onStrokesChanged?(strokes) }

    func undo() {
        guard !strokes.isEmpty else { return }
        strokes.removeLast(); redraw(); onStrokesChanged?(strokes)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        current = [touch.location(in: self)]
        redraw()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }
        let points = event?.coalescedTouches(for: touch)?.map { $0.location(in: self) } ?? [touch.location(in: self)]
        current += points
        redraw()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard !current.isEmpty else { return }
        strokes.append(current)
        current = []
        redraw()
        onStrokesChanged?(strokes)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }

    private func redraw() {
        let path = UIBezierPath()
        for stroke in strokes + (current.isEmpty ? [] : [current]) {
            guard let first = stroke.first else { continue }
            path.move(to: first)
            if stroke.count == 1 { path.addLine(to: CGPoint(x: first.x + 0.5, y: first.y + 0.5)) }
            for point in stroke.dropFirst() { path.addLine(to: point) }
        }
        shape.strokeColor = UIColor.label.resolvedColor(with: traitCollection).cgColor
        guide.strokeColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        shape.path = path.cgPath
    }
}

/// The latest value, readable from any thread.
final class Latest: @unchecked Sendable {
    private let lock = NSLock()
    private var value = ""
    func set(_ new: String) { lock.lock(); value = new; lock.unlock() }
    func get() -> String { lock.lock(); defer { lock.unlock() }; return value }
}

/// Translate mode's own text, which the Telex composer writes into.
final class TextBuffer: TextOutput {
    var text = ""
    func insertText(_ new: String) { text += new }
    func deleteBackward() { if !text.isEmpty { text.removeLast() } }
}
