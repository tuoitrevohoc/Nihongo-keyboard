import StoreKit
import SwiftUI

/// What Pro adds, and the plans. Prices come from the App Store.
struct PlansView: View {
    @EnvironmentObject private var store: ProStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected = ProStore.yearly

    private var selectedProduct: Product? { store.products.first { $0.id == selected } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        ProArt()
                        Text("Nihongo Pro").font(.system(size: 30, weight: .bold))
                        Text(Loc("Hiểu cả câu bạn đang viết, không chỉ từng từ.",
                               "Understand the whole sentence you're writing, not just each word."))
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    Card {
                        Text(Loc("Dòng trên bàn phím", "The line above the keyboard")).font(.subheadline.weight(.semibold))
                        SentenceCompareArt()
                    }
                    Card {
                        feature("character.bubble", Loc("Viết bằng tiếng của bạn, gửi đi bằng tiếng Nhật", "Write in your language, send it in Japanese"))
                        feature("translate", Loc("Biết câu mình viết nghĩa là gì trước khi gửi", "Know what your sentence says before you send it"))
                        feature("list.bullet.rectangle", Loc("Chọn đúng câu ngay lần đầu", "Pick the right sentence the first time"))
                        feature("sparkle.magnifyingglass", Loc("Không còn sợ viết sai ngữ pháp", "Stop worrying about grammar mistakes"))
                        feature("sparkles", Loc("Nói như người bản xứ, không như sách giáo khoa", "Sound like a native, not a textbook"))
                    }
                    plans
                    Text(Loc("Hủy lúc nào cũng được. Các tính năng AI cần máy hỗ trợ Apple Intelligence. Dịch câu cần iOS 26 và bật Truy cập đầy đủ.",
                           "Cancel any time. AI features need a device with Apple Intelligence. Sentence translation needs iOS 26 and Full Access."))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .safeAreaInset(edge: .bottom) { footer }
            .background(Brand.screen.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(Loc("Đóng", "Close")) { dismiss() } }
            }
            .alert("Nihongo Pro", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(store.message ?? "")
            }
        }
    }

    @ViewBuilder private var plans: some View {
        if store.products.isEmpty {
            VStack(spacing: 8) {
                if store.loadFailed {
                    Text(Loc("Chưa tải được các gói từ App Store.", "Couldn't load the plans from the App Store."))
                        .foregroundStyle(.secondary)
                    Button(Loc("Thử lại", "Try again")) { Task { await store.loadProducts() } }
                    #if DEBUG
                    Button(Loc("Giả lập mua Pro (bản phát triển)", "Simulate buying Pro (development build)")) {
                        Task {
                            await store.simulatePurchase()
                            dismiss()
                            ReviewPrompter.shared.ask(.purchase)
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    #endif
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 80)
        } else {
            VStack(spacing: 10) {
                ForEach(store.products, id: \.id) { product in
                    Button { selected = product.id } label: { planRow(product) }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected == product.id ? .isSelected : [])
                }
            }
        }
    }

    private func feature(_ symbol: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            IconTile(symbol: symbol)
            Text(title).font(.subheadline.weight(.semibold))
        }
    }

    private func planRow(_ product: Product) -> some View {
        let yearly = product.id == ProStore.yearly
        return HStack(spacing: 12) {
            Image(systemName: selected == product.id ? "checkmark.circle.fill" : "circle")
                .font(.title3).foregroundStyle(selected == product.id ? Brand.red : Color(uiColor: .systemGray3))
            VStack(alignment: .leading, spacing: 2) {
                Text(yearly ? Loc("Hàng năm", "Yearly") : Loc("Trọn đời", "Lifetime")).font(.headline)
                Text(yearly ? yearlyDetail(product) : Loc("Trả một lần", "Pay once"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(product.displayPrice).font(.headline)
                if yearly { Text(Loc("mỗi năm", "per year")).font(.caption2).foregroundStyle(.secondary) }
            }
        }
        .padding(14)
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(selected == product.id ? Brand.red : .clear, lineWidth: 2))
    }

    private func yearlyDetail(_ product: Product) -> String {
        if let days = store.trialDays {
            return Loc("%1$@ ngày miễn phí, rồi %2$@/năm",
                     "%1$@ days free, then %2$@/year", "\(days)", "\(product.displayPrice)")
        }
        return Loc("Tự gia hạn, hủy lúc nào cũng được", "Renews yearly, cancel any time")
    }

    /// The button offers the trial only when that is what buying will do.
    private var buyTitle: String {
        if selected == ProStore.yearly, let days = store.trialDays {
            return Loc("Dùng thử miễn phí %1$@ ngày", "Try free for %1$@ days", "\(days)")
        }
        return Loc("Tiếp tục", "Continue")
    }

    private var footer: some View {
        VStack(spacing: 4) {
            Button {
                guard let product = selectedProduct else { return }
                Task {
                    guard await store.buy(product) else { return }
                    dismiss()
                    ReviewPrompter.shared.ask(.purchase)
                }
            } label: {
                if store.busy { ProgressView().tint(.white) } else { Text(buyTitle) }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(selectedProduct == nil || store.busy)
            Button(Loc("Khôi phục giao dịch", "Restore purchases")) {
                Task {
                    await store.restore()
                    if store.isPro { dismiss() }
                }
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(store.busy)
            HStack(spacing: 16) {
                Link(Loc("Điều khoản", "Terms"), destination: NihongoLinks.terms)
                Link(Loc("Quyền riêng tư", "Privacy"), destination: NihongoLinks.privacy)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .background(.bar)
    }
}
