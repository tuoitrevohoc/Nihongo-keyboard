import UIKit

extension Theme {
    static let studyBlue = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.56, green: 0.68, blue: 1.0, alpha: 1)
            : UIColor(red: 0.13, green: 0.29, blue: 0.78, alpha: 1)
    }
    static let card = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.09) : UIColor(white: 1, alpha: 0.78)
    }
    static let selectedTile = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.27, green: 0.36, blue: 0.68, alpha: 0.55)
            : UIColor(red: 0.84, green: 0.89, blue: 1.0, alpha: 1)
    }
    static let highlightedRow = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.42, green: 0.55, blue: 1.0, alpha: 0.18)
            : UIColor(red: 0.86, green: 0.91, blue: 1.0, alpha: 1)
    }
    static let wordChip = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 1.0, green: 0.80, blue: 0.35, alpha: 0.20)
            : UIColor(red: 1.0, green: 0.93, blue: 0.76, alpha: 1)
    }
}

/// The writing assistant: tiles across the top, cards of results below. It
/// covers the whole keyboard, so the cards have room to breathe.
final class StudyPanel: UIView {
    enum Tab: CaseIterable {
        case analysis, lookup, grammar, handwriting, translate, keyboard

        /// The tiles on show: translate mode only with Nihongo Pro, so there is no
        /// tile that does nothing. Grammar is set aside for now: Analyse already covers it.
        static var visible: [Tab] { allCases.filter { $0 != .grammar && ($0 != .translate || NihongoPro.isActive) } }

        var look: (title: String, symbol: String, color: UIColor) {
            switch self {
            case .analysis: return (Loc("Phân tích", "Analyse"), "wand.and.stars", .systemIndigo)
            case .lookup: return (Loc("Tra nghĩa", "Lookup"), "character.book.closed.fill", .systemBlue)
            case .grammar: return (Loc("Ngữ pháp", "Grammar"), "checklist", .systemRed)
            case .handwriting: return (Loc("Viết tay", "Write"), "hand.draw", .label)
            case .translate: return (Loc("Dịch", "Translate"), "translate", .systemTeal)
            case .keyboard: return (Loc("Bàn phím", "Keyboard"), "keyboard.chevron.compact.down", .secondaryLabel)
            }
        }
    }

    var onSelect: ((Tab) -> Void)?

    private let tiles = UIStackView()
    private let scroll = UIScrollView()
    private let cards = UIStackView()

    init(selected: Tab) {
        super.init(frame: .zero)

        tiles.distribution = .fillEqually
        tiles.spacing = 6
        for tab in Tab.visible {
            let tile = StudyTile(tab, selected: tab == selected)
            tile.addAction(UIAction { [weak self] _ in self?.onSelect?(tab) }, for: .touchUpInside)
            tiles.addArrangedSubview(tile)
        }
        cards.axis = .vertical
        cards.spacing = 8
        scroll.showsVerticalScrollIndicator = false
        scroll.alwaysBounceVertical = true
        scroll.clipsToBounds = true
        if #available(iOS 26.0, *) {
            for edge in [scroll.topEdgeEffect, scroll.bottomEdgeEffect, scroll.leftEdgeEffect, scroll.rightEdgeEffect] {
                edge.isHidden = true
            }
        }
        for view in [tiles, scroll, cards] as [UIView] { view.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(tiles)
        addSubview(scroll)
        scroll.addSubview(cards)
        NSLayoutConstraint.activate([
            tiles.topAnchor.constraint(equalTo: topAnchor, constant: NihongoKeyboardView.cardY),
            tiles.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            tiles.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            tiles.heightAnchor.constraint(equalToConstant: NihongoKeyboardView.tileHeight),
            scroll.topAnchor.constraint(equalTo: tiles.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            cards.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            cards.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -10),
            cards.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 8),
            cards.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -8),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Replace the cards; the scroll position stays where it is.
    func show(_ views: [UIView]) {
        cards.arrangedSubviews.forEach { $0.removeFromSuperview() }
        views.forEach(cards.addArrangedSubview)
    }
}

/// A tab: a coloured icon over its name. The selected one is tinted and underlined.
final class StudyTile: UIControl {
    private let color: UIColor
    private let icon: UIImageView
    private let label = UILabel()
    private let underline = UIView()

    /// Selected tiles carry the tinted look.
    var chosen = false { didSet { if chosen != oldValue { updateLook() } } }

    convenience init(_ tab: StudyPanel.Tab, selected: Bool) {
        self.init(look: tab.look, selected: selected)
    }

    init(look: (title: String, symbol: String, color: UIColor), selected: Bool) {
        color = look.color
        chosen = selected
        icon = UIImageView(image: UIImage(systemName: look.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .medium)))
        super.init(frame: .zero)
        accessibilityLabel = look.title
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.06
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: 1)

        icon.contentMode = .center
        label.text = look.title
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        underline.backgroundColor = Theme.studyBlue
        underline.layer.cornerRadius = 1.5
        for view in [icon, label, underline] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            // Icon and name, centred together whatever the tile's height.
            icon.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -9),
            icon.centerXAnchor.constraint(equalTo: centerXAnchor),
            icon.heightAnchor.constraint(equalToConstant: 24),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 2),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 3),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -3),
            underline.bottomAnchor.constraint(equalTo: bottomAnchor),
            underline.centerXAnchor.constraint(equalTo: centerXAnchor),
            underline.widthAnchor.constraint(equalToConstant: 30),
            underline.heightAnchor.constraint(equalToConstant: 3),
        ])
        updateLook()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func updateLook() {
        accessibilityTraits = chosen ? [.button, .selected] : .button
        backgroundColor = chosen ? Theme.selectedTile : Theme.card
        icon.tintColor = chosen ? Theme.studyBlue : color
        label.font = .systemFont(ofSize: 12, weight: chosen ? .semibold : .regular)
        label.textColor = chosen ? Theme.studyBlue : .label
        underline.isHidden = !chosen
        updateBorder()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateBorder()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateBorder()
    }

    private func updateBorder() {
        layer.borderWidth = chosen ? 1.5 : 0
        layer.borderColor = UIColor.white.withAlphaComponent(traitCollection.userInterfaceStyle == .dark ? 0.25 : 0.95).cgColor
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.55 : 1 } }
}

/// The pieces cards are made of.
enum Study {
    static func label(_ text: String, size: CGFloat, weight: UIFont.Weight = .regular,
                      color: UIColor = .label, lines: Int = 0) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.numberOfLines = lines
        return label
    }

    static func icon(_ symbol: String, color: UIColor, size: CGFloat) -> UIImageView {
        let view = UIImageView(image: UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)))
        view.tintColor = color
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentCompressionResistancePriority(.required, for: .horizontal)
        return view
    }

    static func column(_ views: [UIView], spacing: CGFloat = 2) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        return stack
    }

    static func row(_ views: [UIView], spacing: CGFloat = 8, alignment: UIStackView.Alignment = .center) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.spacing = spacing
        stack.alignment = alignment
        return stack
    }

    /// Marks the view in a row that takes the spare width. Multi-line labels
    /// beside a flexible spacer collapse to one character wide, so rows use this.
    static func fill<View: UIView>(_ view: View) -> View {
        view.setContentHuggingPriority(.init(1), for: .horizontal)
        view.setContentCompressionResistancePriority(.init(999), for: .horizontal)
        (view as? UIStackView)?.arrangedSubviews.forEach { _ = fill($0) }
        return view
    }

    static func card(_ content: UIView) -> UIView {
        let card = UIView()
        card.backgroundColor = Theme.card
        card.layer.cornerRadius = 16
        card.layer.cornerCurve = .continuous
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.05
        card.layer.shadowRadius = 6
        card.layer.shadowOffset = CGSize(width: 0, height: 2)
        pin(content, in: card, inset: UIEdgeInsets(top: 11, left: 13, bottom: 11, right: 13))
        return card
    }

    static func pin(_ content: UIView, in container: UIView, inset: UIEdgeInsets) {
        content.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: container.topAnchor, constant: inset.top),
            content.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -inset.bottom),
            content.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset.left),
            content.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset.right),
        ])
    }

    /// A small coloured capsule: 正しい, N5, 2 issues.
    static func pill(_ text: String, symbol: String? = nil, color: UIColor) -> UIView {
        let title = label(text, size: 13, weight: .medium, color: color, lines: 1)
        title.setContentHuggingPriority(.required, for: .horizontal)
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        let content = row(([symbol.map { icon($0, color: color, size: 11) }, title] as [UIView?]).compactMap { $0 }, spacing: 4)
        let pill = UIView()
        pill.backgroundColor = color.withAlphaComponent(0.15)
        pill.layer.cornerRadius = 13
        pin(content, in: pill, inset: UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10))
        return pill
    }

    /// The outlined capsule that applies a suggestion.
    static func actionButton(_ title: String, enabled: Bool = true, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.setTitleColor(Theme.studyBlue, for: .normal)
        button.setTitleColor(.secondaryLabel, for: .disabled)
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        button.backgroundColor = Theme.card
        button.layer.cornerRadius = 15
        button.layer.borderWidth = 1
        button.layer.borderColor = UIColor.systemGray3.cgColor
        button.isEnabled = enabled
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    /// A suggestion inside a card: its text on the left, the button on the right.
    static func suggestion(_ views: [UIView], highlighted: Bool, button: UIButton) -> UIView {
        let content = row([fill(column(views)), button])
        let view = UIView()
        view.backgroundColor = highlighted ? Theme.highlightedRow : .clear
        view.layer.cornerRadius = 10
        view.layer.cornerCurve = .continuous
        pin(content, in: view, inset: UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 6))
        return view
    }

    /// A word of the sentence, which looks itself up when tapped.
    static func wordChip(_ word: String, action: @escaping () -> Void) -> UIView {
        let button = UIButton(type: .system)
        button.setTitle(word, for: .normal)
        button.setTitleColor(.label, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 15)
        button.contentEdgeInsets = UIEdgeInsets(top: 3, left: 8, bottom: 3, right: 8)
        button.backgroundColor = Theme.wordChip
        button.layer.cornerRadius = 8
        button.layer.cornerCurve = .continuous
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }
}

/// Lays its subviews out left to right, wrapping like text.
final class FlowView: UIView {
    private var height: CGFloat = 0
    private let gap: CGFloat = 5

    init(_ items: [UIView]) {
        super.init(frame: .zero)
        items.forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for item in subviews {
            let size = item.sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
            if x > 0, x + size.width > bounds.width { x = 0; y += line + gap; line = 0 }
            item.frame = CGRect(origin: CGPoint(x: x, y: y), size: CGSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + gap
            line = max(line, size.height)
        }
        if y + line != height {
            height = y + line
            invalidateIntrinsicContentSize()
        }
    }
}
