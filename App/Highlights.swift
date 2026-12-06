import SwiftUI

/// The Home card for translating your own sentence into Japanese (Nihongo Pro).
struct TranslateHighlightCard: View {
    var isPro: Bool
    var onTry: () -> Void
    var onPlans: () -> Void

    var body: some View {
        Card {
            HStack(spacing: 12) {
                IconTile(symbol: "translate", color: .teal)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(Loc("Dịch sang tiếng Nhật", "Translate into Japanese")).font(.headline)
                        if !isPro { ProBadge() }
                    }
                    Text(Loc("Viết bằng tiếng của bạn, gửi đi bằng tiếng Nhật.",
                             "Write in your language, send it in Japanese."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            TranslatePicture()
            VStack(alignment: .leading, spacing: 8) {
                step(1, Loc("Viết câu bằng bàn phím quen thuộc của bạn", "Write a sentence with your usual keyboard"))
                step(2, Loc("Chuyển sang Nihongo và chạm **Dịch**", "Switch to Nihongo and tap **Translate**"))
                step(3, Loc("Câu tiếng Nhật thay vào chỗ câu gốc", "The Japanese replaces your sentence"))
            }
            Label(Loc("Dịch ngay trên iPhone, không gửi đi đâu cả.", "Translated on your iPhone. Nothing is sent anywhere."),
                  systemImage: "lock.fill")
                .font(.footnote).foregroundStyle(.secondary)
            Button(isPro ? Loc("Thử ngay", "Try it now") : Loc("Mở khóa với Nihongo Pro", "Unlock with Nihongo Pro"),
                   action: isPro ? onTry : onPlans)
                .font(.subheadline.weight(.semibold))
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.caption.weight(.bold)).foregroundStyle(.teal)
                .frame(width: 20, height: 20)
                .background(Color.teal.opacity(0.14), in: Circle())
            Text(.init(text)).font(.subheadline)
        }
    }
}

/// Your sentence turning into Japanese, as in the keyboard.
struct TranslatePicture: View {
    var body: some View {
        HStack(spacing: 10) {
            Text(Loc("Hẹn gặp bạn ngày mai nhé!", "See you tomorrow!"))
                .font(.subheadline)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Brand.key, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right").font(.subheadline.weight(.bold)).foregroundStyle(.teal)
            VStack(spacing: 1) {
                Text("また あした").font(.caption2).foregroundStyle(.secondary)
                Text("また明日！").font(.title3.weight(.semibold))
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.teal.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(10)
        .background(Brand.screen, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// What Nihongo does not do with your data. Keep every line true: there is no
/// analytics, no account and no server of ours in the app or the keyboard.
struct PrivacyCard: View {
    var body: some View {
        Card {
            HStack(spacing: 12) {
                IconTile(symbol: "lock.shield.fill", color: Brand.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Loc("Mọi thứ ở lại trên iPhone", "Everything stays on your iPhone")).font(.headline)
                    Text(Loc("Từ điển, gợi ý, AI và bản dịch đều chạy ngay trên máy.",
                             "The dictionary, suggestions, AI and translation all run on the device."))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                PrivacyPoint(text: Loc("Không thu thập dữ liệu", "No data collected"))
                PrivacyPoint(text: Loc("Không máy chủ, không tài khoản", "No servers, no account"))
                PrivacyPoint(text: Loc("Không theo dõi, không quảng cáo", "No tracking, no ads"))
            }
        }
    }
}

struct PrivacyPoint: View {
    var text: String

    var body: some View {
        Label {
            Text(text).font(.subheadline.weight(.medium))
        } icon: {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.green)
        }
    }
}
