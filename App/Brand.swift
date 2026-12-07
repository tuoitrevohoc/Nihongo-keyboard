import SwiftUI

enum Brand {
    static let red = Color(uiColor: Theme.accent)
    static let gradient = LinearGradient(colors: [Color(red: 1, green: 0.353, blue: 0.306),
                                                  Color(red: 0.851, green: 0.118, blue: 0.212)],
                                         startPoint: .top, endPoint: .bottom)
    static let green = Color(uiColor: .systemGreen)
    static let screen = Color(uiColor: .systemGroupedBackground)
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
    /// A light key in the pictures; it has to stand out on a card in dark mode too.
    static let key = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.26, alpha: 1) : .white })
}

/// A rounded panel on the grouped background.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 44)
            // The whole row is the button, not just the letters.
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// The app's mark: the same あ on a key as the icon.
struct LogoTile: View {
    var size: CGFloat = 72

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(Brand.gradient)
            .frame(width: size, height: size)
            .overlay(Text("あ").font(.system(size: size * 0.56, weight: .bold)).foregroundStyle(.white))
            .accessibilityHidden(true)
    }
}

/// An SF Symbol in a tinted rounded square.
struct IconTile: View {
    var symbol: String
    var color: Color = Brand.red

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(color.opacity(0.14))
            .frame(width: 36, height: 36)
            .overlay(Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(color))
            .accessibilityHidden(true)
    }
}

struct IconRow: View {
    var symbol: String
    var title: String
    var detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct ProBadge: View {
    var body: some View {
        Text("PRO").font(.caption2.weight(.heavy)).foregroundStyle(.white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Brand.gradient, in: Capsule())
            .accessibilityLabel("Nihongo Pro")
    }
}

/// A row standing in for a paid feature; tapping it opens the plans.
struct LockedRow: View {
    var title: String
    var detail: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(symbol: "lock.fill")
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        ProBadge()
                    }
                    Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .buttonStyle(.plain)
    }
}

/// UIKit-styled text (the keyboard's renderers) for SwiftUI.
func styled(_ text: NSAttributedString) -> AttributedString {
    (try? AttributedString(text, including: \.uiKit)) ?? AttributedString(text.string)
}
