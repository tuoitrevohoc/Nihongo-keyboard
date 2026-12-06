import StoreKit
import SwiftUI
import UIKit

/// Asks "How is Nihongo?" before the App Store's rating request: 👍 goes on to
/// that request, 👎 offers an email to support instead. `AppPrompts.takeReview`
/// decides when; the sheet hangs off the app's root view.
@MainActor
final class ReviewPrompter: ObservableObject {
    static let shared = ReviewPrompter()
    static let supportEmail = "support@88stechnologies.com"

    @Published var isAsking = false

    /// Asks after `delay`, when the moment is due and nothing else is on screen.
    func ask(_ moment: ReviewMoment, after delay: TimeInterval = 0.8) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [self] in
            guard !isAsking, !Self.isPresenting, AppPrompts.takeReview(moment) else { return }
            isAsking = true
        }
    }

    /// A sheet or cover is already up: SwiftUI would not show this one over it.
    private static var isPresenting: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let root = windows.first(where: \.isKeyWindow)?.rootViewController ?? windows.first?.rootViewController
        else { return true }
        return root.presentedViewController != nil
    }

    static var feedbackURL: URL? {
        var parts = URLComponents()
        parts.scheme = "mailto"
        parts.path = supportEmail
        let device = UIDevice.current
        parts.queryItems = [
            URLQueryItem(name: "subject", value: Loc("Góp ý về Nihongo", "Feedback on Nihongo")),
            URLQueryItem(name: "body", value: "\n\n—\nNihongo \(AppPrompts.appVersion) · \(device.model) · iOS \(device.systemVersion)"),
        ]
        return parts.url
    }
}

extension View {
    /// Shows the "How is Nihongo?" sheet when `ReviewPrompter` asks. Put it once, on the root.
    func reviewPrompt() -> some View { modifier(ReviewPromptModifier()) }
}

private struct ReviewPromptModifier: ViewModifier {
    @ObservedObject private var prompter = ReviewPrompter.shared
    @Environment(\.requestReview) private var requestReview
    @State private var liked = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $prompter.isAsking, onDismiss: {
            guard liked else { return }
            liked = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { requestReview() }
        }) {
            ReviewPromptSheet {
                liked = true
                AppPrompts.noteLiked()
                prompter.isAsking = false
            }
        }
    }
}

private struct ReviewPromptSheet: View {
    let onLike: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var disliked = false
    @State private var mailFailed = false

    var body: some View {
        VStack(spacing: 18) {
            LogoTile(size: 56)
            if disliked { feedback } else { question }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .frame(maxWidth: 480)
        .presentationDetents([.height(disliked ? 360 : 330)])
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder private var question: some View {
        Text(Loc("Bạn thấy Nihongo thế nào?", "How are you finding Nihongo?"))
            .font(.title3.bold()).multilineTextAlignment(.center)
        HStack(spacing: 12) {
            choice("👎", Loc("Chưa ổn", "Not great")) { withAnimation { disliked = true } }
            choice("👍", Loc("Thích", "I like it"), action: onLike)
        }
        Button(Loc("Để sau", "Not now")) { dismiss() }
            .buttonStyle(SecondaryButtonStyle())
    }

    @ViewBuilder private var feedback: some View {
        VStack(spacing: 6) {
            Text(Loc("Cảm ơn bạn đã cho biết", "Thanks for telling us"))
                .font(.title3.bold())
            Text(Loc("Nihongo cần sửa gì? Gửi vài dòng cho chúng tôi, chúng tôi đọc hết.",
                     "What should Nihongo do better? Send us a few lines; we read every one."))
                .font(.subheadline).foregroundStyle(.secondary)
            if mailFailed {
                Text(Self.address).font(.subheadline.weight(.semibold)).textSelection(.enabled).padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        Button(Loc("Gửi email góp ý", "Email feedback")) {
            guard let url = ReviewPrompter.feedbackURL else { return mailFailed = true }
            openURL(url) { opened in
                if opened { dismiss() } else { mailFailed = true }
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        Button(Loc("Đóng", "Close")) { dismiss() }
            .buttonStyle(SecondaryButtonStyle())
    }

    private static var address: String { ReviewPrompter.supportEmail }

    private func choice(_ emoji: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Text(emoji).font(.system(size: 36))
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity, minHeight: 96)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
