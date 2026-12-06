import SwiftUI
import UIKit

struct TryKeyboardView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Playground()
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationTitle(Loc("Thử bàn phím", "Try the keyboard"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button(Loc("Xong", "Done")) { dismiss() } }
                }
        }
    }
}

/// The keyboard itself, typing into a local text view.
struct Playground: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { PlaygroundView() }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

final class PlaygroundView: UIView, HostContext, UITextViewDelegate {
    private let text = UITextView()
    private let composer = Composer()
    private lazy var keyboard = NihongoKeyboardView(composer: composer, host: self)

    init() {
        super.init(frame: .zero)
        composer.output = self
        keyboard.showsGlobe = false
        text.font = .systemFont(ofSize: 20)
        text.inputView = UIView() // keep the system keyboard away
        text.backgroundColor = .systemBackground
        text.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        text.delegate = self
        backgroundColor = .systemGray5
        addSubview(text)
        addSubview(keyboard)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = keyboard.intrinsicContentSize.height
        let bottom = safeAreaInsets.bottom
        text.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - height - bottom)
        keyboard.frame = CGRect(x: 0, y: bounds.height - height - bottom, width: bounds.width, height: height)
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        if !keyboard.owns(textBefore: textBefore) { composer.reset() }
        keyboard.hostTextChanged()
    }

    private var cursor: Int { text.selectedRange.location }
    var textBefore: String? { (text.text as NSString).substring(to: min(cursor, (text.text as NSString).length)) }
    var textAfter: String? {
        let ns = text.text as NSString
        let end = min(text.selectedRange.location + text.selectedRange.length, ns.length)
        return ns.substring(from: end)
    }
    var selectedText: String? {
        text.selectedRange.length > 0 ? (text.text as NSString).substring(with: text.selectedRange) : nil
    }
    func moveCursor(by offset: Int) {
        let length = (text.text as NSString).length
        text.selectedRange = NSRange(location: max(0, min(length, cursor + offset)), length: 0)
    }
    func insertText(_ string: String) { text.insertText(string) }
    func deleteBackward() { text.deleteBackward() }
}
