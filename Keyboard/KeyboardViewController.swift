import UIKit

final class KeyboardViewController: UIInputViewController, HostContext {
    private let composer = Composer()
    private lazy var keyboard = NihongoKeyboardView(composer: composer, host: self)

    override func viewDidLoad() {
        super.viewDidLoad()
        composer.output = self
        // Apple's documented globe key: a control whose every touch goes to the system.
        keyboard.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboard)
        NSLayoutConstraint.activate([
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // The system's edge gestures hold back touches on the outer keys until they fail.
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        SentenceTranslator.shared.hasFullAccess = hasFullAccess
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
        keyboard.reloadSettings()
        appearedAt = Date()
    }

    /// When the keyboard last came up: the host may tell its text a moment later.
    private var appearedAt = Date.distantPast

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        keyboard.resumeLeftRomaji(forget: false)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        keyboard.showsGlobe = needsInputModeSwitchKey
        keyboard.returnTitle = returnTitle
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        keyboard.rememberLeftRomaji()
        composer.commit()
    }

    override func selectionDidChange(_ textInput: UITextInput?) { hostChanged() }
    override func textDidChange(_ textInput: UITextInput?) { hostChanged() }

    /// The user moved the cursor or the host replaced text: stop rewriting the kana we typed.
    private func hostChanged() {
        if !keyboard.owns(textBefore: textBefore) {
            keyboard.rememberLeftRomaji()
            composer.reset()
        } else if !composer.isComposing, Date().timeIntervalSince(appearedAt) < 2 {
            keyboard.resumeLeftRomaji(forget: false)
        }
        keyboard.hostTextChanged()
    }

    private var returnTitle: String? {
        switch textDocumentProxy.returnKeyType ?? .default {
        case .go, .route: return "開く"
        case .search, .google, .yahoo: return "検索"
        case .send: return "送信"
        case .done: return "完了"
        case .next: return "次へ"
        case .join: return "参加"
        default: return nil
        }
    }

    // MARK: HostContext

    var textBefore: String? { textDocumentProxy.documentContextBeforeInput }
    var textAfter: String? { textDocumentProxy.documentContextAfterInput }
    var selectedText: String? { textDocumentProxy.selectedText }
    var learnsPicks: Bool {
        // Custom keyboards never show in password fields; these are the other private ones.
        let quiet: Set<UIKeyboardType> = [.emailAddress, .URL, .numberPad, .phonePad, .namePhonePad,
                                          .decimalPad, .asciiCapableNumberPad, .numbersAndPunctuation]
        if quiet.contains(textDocumentProxy.keyboardType ?? .default) { return false }
        if textDocumentProxy.isSecureTextEntry == true { return false }
        guard let type = textDocumentProxy.textContentType ?? nil else { return true }
        let quietTypes: Set<UITextContentType> = [.password, .newPassword, .oneTimeCode, .username,
                                                 .emailAddress, .telephoneNumber, .creditCardNumber, .URL,
                                                 .fullStreetAddress, .postalCode]
        return !quietTypes.contains(type)
    }
    func moveCursor(by offset: Int) { textDocumentProxy.adjustTextPosition(byCharacterOffset: offset) }
    func insertText(_ text: String) { textDocumentProxy.insertText(text) }
    func deleteBackward() { textDocumentProxy.deleteBackward() }
}
