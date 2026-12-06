import StoreKit
import SwiftUI

/// Home: one card to try or set up the keyboard, one short list that opens the
/// details, and a slim Pro row. Everything else lives a tap away, so the screen
/// fits without scrolling.
struct HomeView: View {
    @Binding var tab: AppTab
    @EnvironmentObject private var store: ProStore
    @EnvironmentObject private var keyboard: KeyboardStatus
    @State private var showSetup = false
    @State private var showTry = false
    @State private var showPlans = false
    @State private var detail: HomeDetail?
    @State private var showCustomize = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    heroCard
                    featureList
                    if keyboard.isAdded && !store.isPro { proRow }
                }
                .padding(16)
            }
            .background(Brand.screen.ignoresSafeArea())
            .navigationTitle("Nihongo")
            .navigationDestination(isPresented: $showCustomize) { CustomizeKeyboardView() }
        }
        .fullScreenCover(isPresented: $showSetup) { OnboardingView { showSetup = false } }
        .fullScreenCover(isPresented: $showTry) { TryKeyboardView() }
        .sheet(isPresented: $showPlans) { PlansView() }
        .sheet(item: $detail) { detail in
            HomeDetailSheet(detail: detail, isPro: store.isPro,
                            onTry: { leaveDetail { showTry = true } },
                            onPlans: { leaveDetail { showPlans = true } })
        }
        .onAppear(perform: askForRating)
    }

    /// Closes the detail sheet, then opens the next screen once it is gone.
    private func leaveDetail(then open: @escaping () -> Void) {
        detail = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: open)
    }

    /// "How is Nihongo?" once the keyboard is in real use, at most every few months;
    /// never over an error, a sheet or the Pro offer.
    private func askForRating() {
        guard store.message == nil else { return }
        ReviewPrompter.shared.ask(.usage, after: 2)
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(keyboard.isAdded ? Loc("Bàn phím đã sẵn sàng", "The keyboard is ready")
                                   : Loc("Chưa thêm bàn phím", "The keyboard isn't added yet"),
                  systemImage: keyboard.isAdded ? "checkmark" : "keyboard")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.white.opacity(0.22), in: Capsule())
                .padding([.horizontal, .top], 16)

            if keyboard.isAdded { readyContent } else { setupContent }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.gradient, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var readyContent: some View {
        Button { showTry = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(Loc("Thử bàn phím", "Try the keyboard")).font(.title2.weight(.bold))
                    Image(systemName: "arrow.right").font(.title3.weight(.bold))
                }
                Text(Loc("Trong app bất kỳ, giữ nút 🌐 và chọn Nihongo.", "In any app, hold 🌐 and choose Nihongo."))
                    .font(.subheadline).opacity(0.9)
                    .multilineTextAlignment(.leading)
                // The top of the keyboard, cut off at the card's edge.
                Color.clear
                    .frame(height: 112)
                    .overlay(alignment: .top) { KeyboardPicture().fixedSize(horizontal: false, vertical: true) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.top, 14)
            }
            .padding([.horizontal, .top], 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Loc("Thêm bàn phím Nihongo", "Add the Nihongo keyboard")).font(.title2.weight(.bold))
            Text(Loc("Làm theo vài bước ngắn để gõ được trong mọi app.", "A few short steps to use it in every app."))
                .font(.subheadline).opacity(0.9)
            Button { showSetup = true } label: {
                Text(Loc("Tiếp tục cài đặt", "Continue setup"))
                    .font(.headline).foregroundStyle(Brand.red)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .padding(.top, 14)
            Button { showTry = true } label: {
                HStack(spacing: 4) {
                    Text(Loc("Gõ thử ngay trong app", "Type right here in the app"))
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.medium)).opacity(0.9)
                .frame(maxWidth: .infinity, minHeight: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }

    // MARK: - List

    private var featureList: some View {
        VStack(spacing: 0) {
            ForEach(HomeDetail.allCases) { item in
                Button {
                    if item == .customize { showCustomize = true } else { detail = item }
                } label: { row(item) }
                    .buttonStyle(.plain)
                if item != HomeDetail.allCases.last {
                    Divider().padding(.leading, 62)
                }
            }
        }
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func row(_ item: HomeDetail) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: item.symbol, color: item.color)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title).font(.headline).foregroundStyle(.primary)
                    if item == .translate && !store.isPro { ProBadge() }
                }
                Text(item.summary).font(.footnote).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: - Pro

    private var proRow: some View {
        Button { showPlans = true } label: {
            HStack(spacing: 12) {
                ProBadge()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nihongo Pro").font(.headline).foregroundStyle(.primary)
                    Text(Loc("Dịch cả câu, kiểm tra bằng AI, cách nói tự nhiên.", "Sentence translation, AI checks, natural phrasing."))
                        .font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Text(Loc("Xem các gói", "See plans"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Brand.gradient, in: Capsule())
            }
            .padding(14)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Brand.red.opacity(0.25)))
        }
        .buttonStyle(.plain)
    }
}

/// The details behind each row on Home.
enum HomeDetail: String, CaseIterable, Identifiable {
    case translate, howTo, privacy, customize

    var id: String { rawValue }

    var title: String {
        switch self {
        case .translate: return Loc("Dịch sang tiếng Nhật", "Translate into Japanese")
        case .howTo: return Loc("Cách dùng", "How it works")
        case .privacy: return Loc("Mọi thứ ở lại trên iPhone", "Everything stays on your iPhone")
        case .customize: return Loc("Tùy chỉnh bàn phím", "Customize your keyboard")
        }
    }

    var summary: String {
        switch self {
        case .translate:
            return Loc("Viết bằng tiếng của bạn, gửi đi bằng tiếng Nhật.", "Write in your language, send it in Japanese.")
        case .howTo:
            return [Loc("Chọn chữ", "Pick words"), Loc("Xem mọi lựa chọn", "See every candidate"), Loc("Tra từ", "Look up")]
                .joined(separator: " · ")
        case .privacy:
            return [Loc("Không thu thập dữ liệu", "No data collected"), Loc("Không máy chủ, không tài khoản", "No servers, no account")]
                .joined(separator: " · ")
        case .customize:
            return [Loc("Dịch cả câu", "Sentence translation"), Loc("Nghĩa hoặc cách đọc", "Meaning or reading"), Loc("Dấu chấm", "Period")]
                .joined(separator: " · ")
        }
    }

    var symbol: String {
        switch self {
        case .translate: return "translate"
        case .howTo: return "hand.tap"
        case .privacy: return "lock.shield.fill"
        case .customize: return "slider.horizontal.3"
        }
    }

    var color: Color {
        switch self {
        case .translate: return .teal
        case .howTo: return .orange
        case .privacy: return Brand.green
        case .customize: return .indigo
        }
    }
}

/// One detail as a sheet, with the same cards Home used to show inline.
struct HomeDetailSheet: View {
    var detail: HomeDetail
    var isPro: Bool
    var onTry: () -> Void
    var onPlans: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    switch detail {
                    case .translate: TranslateHighlightCard(isPro: isPro, onTry: onTry, onPlans: onPlans)
                    case .howTo: HowToCard()
                    case .privacy: PrivacyCard()
                    case .customize: EmptyView()
                    }
                }
                .padding(16)
            }
            .background(Brand.screen.ignoresSafeArea())
            .navigationTitle(detail.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(Loc("Xong", "Done")) { dismiss() }.font(.body.weight(.semibold))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The three tips that used to sit on Home.
struct HowToCard: View {
    var body: some View {
        Card {
            IconRow(symbol: "hand.tap", title: Loc("Chọn chữ", "Pick words"),
                    detail: Loc("Gõ romaji và chọn trên thanh gợi ý. Sau mỗi chữ, Nihongo đoán chữ tiếp theo.",
                              "Type romaji and pick from the bar. After each word, Nihongo predicts the next."))
            IconRow(symbol: "chevron.down", title: Loc("Xem mọi lựa chọn", "See every candidate"),
                    detail: Loc("Nút ⌄ mở danh sách kèm nghĩa. Giữ một gợi ý để tra nghĩa.",
                              "The ⌄ button lists them with meanings. Hold a candidate to look it up."))
            IconRow(symbol: "square.grid.2x2", title: Loc("Mở công cụ", "Open the tools"),
                    detail: Loc("Hàng thẻ trên cùng mở phân tích, tra nghĩa và viết tay.",
                              "The tiles along the top open analysis, lookup and handwriting."))
        }
    }
}
