import StoreKit
import SwiftUI

/// The first run, one thing per screen: add the keyboard, allow Full Access, pick
/// the meaning language, try it. Each step that can be checked ticks itself when
/// the person comes back from Settings.
struct OnboardingView: View {
    var finish: () -> Void

    private enum Step: Int, CaseIterable { case welcome, add, access, language, tryIt }

    @EnvironmentObject private var keyboard: KeyboardStatus
    /// Kept across launches: iOS quits the app when Full Access is switched in
    /// Settings, and the person should come back to where they were.
    @AppStorage("onboardingStep") private var savedStep = Step.welcome.rawValue
    @State private var step = Step.welcome
    @State private var forward = true
    @State private var language = GlossLanguage.setting
    @State private var sample = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                content
                    .frame(maxWidth: 520)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 16)
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .scrollDismissesKeyboard(.interactively)
            actions.frame(maxWidth: 520).padding(.horizontal, 24).padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .background(Brand.screen.ignoresSafeArea())
        .onAppear { step = Step(rawValue: savedStep) ?? .welcome }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                go(to: Step(rawValue: step.rawValue - 1) ?? .welcome)
            } label: {
                Image(systemName: "chevron.left").font(.headline).frame(width: 36, height: 36)
            }
            .opacity(step == .welcome ? 0 : 1)
            .disabled(step == .welcome)
            .accessibilityLabel(Loc("Quay lại", "Back"))
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.rawValue) { item in
                    Capsule().fill(item.rawValue <= step.rawValue ? Brand.red : Color(uiColor: .systemGray5)).frame(height: 5)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(Loc("Bước %1$@ trên %2$@",
                                  "Step %1$@ of %2$@", "\(step.rawValue + 1)", "\(Step.allCases.count)"))
            Color.clear.frame(width: 36, height: 36)
        }
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: welcome
        case .add: addKeyboard
        case .access: fullAccess
        case .language: meaningLanguage
        case .tryIt: tryIt
        }
    }

    private var welcome: some View {
        VStack(spacing: 28) {
            VStack(spacing: 10) {
                WelcomeArt()
                Text("Nihongo").font(.system(size: 34, weight: .bold))
                Text(Loc("Bàn phím học tiếng Nhật", "Japanese Learning Keyboard"))
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Card {
                IconRow(symbol: "character.cursor.ibeam", title: Loc("Gõ romaji cả câu", "Type whole sentences in romaji"),
                        detail: Loc("Chọn chữ trên thanh gợi ý, Nihongo đoán luôn chữ tiếp theo.",
                                  "Pick from the bar, and Nihongo predicts the next word."))
                IconRow(symbol: "text.book.closed", title: Loc("Thấy nghĩa ngay khi gõ", "See meanings as you type"),
                        detail: Loc("Nghĩa bằng ngôn ngữ của bạn, ngay trên bàn phím.",
                                  "In your language, right on the keyboard."))
                IconRow(symbol: "pencil.and.scribble", title: Loc("Viết tay và sửa ngữ pháp", "Handwriting and grammar help"),
                        detail: Loc("Vẽ chữ chưa biết cách đọc, xem lỗi người học hay gặp.",
                                  "Draw a character you can't read, and catch common learner mistakes."))
                IconRow(symbol: "translate", title: Loc("Dịch sang tiếng Nhật", "Translate into Japanese"),
                        detail: Loc("Viết bằng tiếng của bạn, Nihongo đổi cả câu sang tiếng Nhật.",
                                  "Write in your language, and Nihongo turns the sentence into Japanese."))
            }
        }
    }

    private var addKeyboard: some View {
        VStack(alignment: .leading, spacing: 20) {
            AddKeyboardArt(added: keyboard.isAdded)
            stepTitle(Loc("Thêm bàn phím Nihongo", "Add the Nihongo keyboard"),
                      Loc("Chỉ mất một phút, trong Cài đặt của iPhone.", "It takes a minute, in the iPhone's Settings."))
            Card {
                instruction(1, Loc("Mở **Cài đặt** rồi chọn **Cài đặt chung**", "Open **Settings** and choose **General**"))
                instruction(2, Loc("Chọn **Bàn phím**, rồi **Bàn phím** lần nữa", "Choose **Keyboard**, then **Keyboards**"))
                instruction(3, Loc("Nhấn **Thêm bàn phím mới…**", "Tap **Add New Keyboard…**"))
                instruction(4, Loc("Chọn **Nihongo**", "Choose **Nihongo**"))
            }
            if keyboard.isAdded { doneBadge(Loc("Đã thêm bàn phím", "Keyboard added")) }
        }
    }

    private var fullAccess: some View {
        VStack(alignment: .leading, spacing: 20) {
            FullAccessArt()
            // Privacy first: the iOS warning that follows reads as if the keyboard sent things away.
            Card {
                IconRow(symbol: "lock.shield", title: Loc("Nihongo không thu thập, không lưu, không gửi dữ liệu",
                                                          "Nihongo collects, stores and sends nothing"),
                        detail: Loc("Mọi tính toán chạy ngay trên iPhone: không máy chủ, không theo dõi, kể cả khi bật quyền này.",
                                  "Everything is computed on your iPhone: no servers, no tracking, even with this permission on."))
            }
            stepTitle(Loc("Truy cập đầy đủ (không bắt buộc)", "Full Access (optional)"),
                      Loc("Bạn có thể bỏ qua. Gõ chữ, xem nghĩa, tra từ và viết tay đều chạy khi không bật. Chỉ tính năng dịch cần quyền này.",
                        "You can skip this. Typing, meanings, lookup and handwriting all work without it. Only translation needs it."))
            Label(Loc("iOS hiện cùng một cảnh báo cho mọi bàn phím. Điều đó không có nghĩa là Nihongo gửi gì đi.",
                      "iOS shows the same warning for every keyboard. It doesn't mean Nihongo sends anything."),
                  systemImage: "exclamationmark.triangle")
                .font(.footnote).foregroundStyle(.secondary)
            Text(.init(Loc("Trong **Cài đặt chung › Bàn phím › Bàn phím**, chọn **Nihongo** rồi bật công tắc:",
                         "In **General › Keyboard › Keyboards**, choose **Nihongo** and turn on the switch:")))
            SettingsMock(rows: [("Nihongo", true), (Loc("Cho phép truy cập đầy đủ", "Allow Full Access"), keyboard.fullAccess == true)],
                         highlight: 1)
            Card {
                IconRow(symbol: "translate", title: Loc("Vì sao cần bật", "Why it's needed"),
                        detail: Loc("iOS chỉ cho bàn phím dùng dịch câu của Apple khi có quyền này.",
                                  "iOS lets a keyboard use Apple's sentence translation only with this permission."))
            }
            if keyboard.fullAccess == true { doneBadge(Loc("Đã bật truy cập đầy đủ", "Full Access is on")) }
        }
    }

    private var meaningLanguage: some View {
        VStack(alignment: .leading, spacing: 20) {
            LanguageArt()
            stepTitle(Loc("Chọn ngôn ngữ nghĩa", "Choose the meaning language"),
                      Loc("Nghĩa của từ tiếng Nhật sẽ hiện bằng ngôn ngữ này. Bạn đổi lại được bất cứ lúc nào.",
                        "Meanings of Japanese words appear in this language. You can change it any time."))
            VStack(spacing: 10) {
                ForEach(MeaningLanguageOption.all) { option in
                    Button {
                        language = option.id
                        GlossLanguage.setting = option.id
                    } label: {
                        HStack(spacing: 12) {
                            Text(option.mark).font(.title2).frame(width: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(option.title).font(.headline).foregroundStyle(.primary)
                                if let detail = option.detail {
                                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Image(systemName: language == option.id ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(language == option.id ? Brand.red : Color(uiColor: .systemGray3))
                        }
                        .padding(14)
                        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(language == option.id ? Brand.red : .clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(language == option.id ? .isSelected : [])
                }
            }
        }
    }

    private var hasJapanese: Bool {
        sample.contains { $0.isKanji || $0.isHiragana || $0.isKatakana }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepTitle(Loc("Thử gõ một câu", "Try it out"),
                      Loc("Dùng chính bàn phím Nihongo ở ngay ô bên dưới.", "Use the real Nihongo keyboard in the box below."))
            KeyboardPicture().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Card {
                instruction(1, Loc("Nhấn vào ô bên dưới", "Tap the box below"))
                instruction(2, Loc("Giữ nút 🌐 và chọn **Nihongo**", "Hold 🌐 and choose **Nihongo**"))
                instruction(3, Loc("Gõ **nihao** rồi chọn **你好**", "Type **nihao**, then pick **你好**"))
            }
            TextField(Loc("Gõ ở đây", "Type here"), text: $sample, axis: .vertical)
                .font(.title2)
                .lineLimit(2...4)
                .focused($typing)
                .padding(14)
                .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onChange(of: sample) { _ in keyboard.refresh() }
            if hasJapanese { doneBadge(Loc("Tuyệt, bạn đã gõ được tiếng Nhật!", "Great, you're writing Japanese!")) }
        }
        .onChange(of: hasJapanese) { wrote in
            // Ask once, right after the first success, while it still feels good.
            guard wrote else { return }
            ReviewPrompter.shared.ask(.tryIt, after: 1.2)
        }
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 4) {
            switch step {
            case .welcome:
                // Under the button's top, so it shows whatever the screen and language.
                Label(Loc("Không thu thập dữ liệu · Không máy chủ · Không theo dõi", "No data collected · No servers · No tracking"),
                      systemImage: "lock.shield.fill")
                    .font(.footnote.weight(.medium)).foregroundStyle(Brand.green)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .padding(.bottom, 6)
                primary(Loc("Bắt đầu", "Get started")) { go(to: .add) }
            case .add:
                if keyboard.isAdded {
                    primary(Loc("Tiếp tục", "Continue")) { go(to: .access) }
                } else {
                    primary(Loc("Mở Cài đặt", "Open Settings")) { KeyboardStatus.openSettings() }
                    Button(Loc("Tôi đã bật rồi", "I've turned it on")) {
                        keyboard.confirm()
                        go(to: .access)
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
            case .access:
                if keyboard.fullAccess == true {
                    primary(Loc("Tiếp tục", "Continue")) { go(to: .language) }
                } else {
                    primary(Loc("Mở Cài đặt", "Open Settings")) { KeyboardStatus.openSettings() }
                    Button(Loc("Bỏ qua, để sau", "Skip for now")) { go(to: .language) }.buttonStyle(SecondaryButtonStyle())
                }
            case .language:
                primary(Loc("Tiếp tục", "Continue")) { go(to: .tryIt) }
            case .tryIt:
                primary(Loc("Hoàn tất", "Finish"), action: finish)
            }
        }
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(PrimaryButtonStyle())
    }

    private func go(to next: Step) {
        typing = false
        forward = next.rawValue > step.rawValue
        withAnimation(.easeInOut(duration: 0.25)) { step = next }
        savedStep = next.rawValue
    }

    private func stepTitle(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 28, weight: .bold))
            Text(detail).font(.body).foregroundStyle(.secondary)
        }
    }

    private func instruction(_ number: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").font(.footnote.weight(.bold)).foregroundStyle(.white)
                .frame(width: 26, height: 26).background(Brand.red, in: Circle())
            Text(.init(text)).font(.body)
        }
    }

    private func doneBadge(_ text: String) -> some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Brand.green)
    }
}

/// The choices for the meaning language.
struct MeaningLanguageOption: Identifiable {
    var id: String
    var mark: String
    var title: String
    var detail: String?

    static var all: [MeaningLanguageOption] {
        [MeaningLanguageOption(id: "auto", mark: "📱", title: Loc("Theo iPhone", "Same as iPhone"),
                               detail: GlossLanguage.device.name)]
            + GlossLanguage.allCases.map { MeaningLanguageOption(id: $0.rawValue, mark: $0.flag, title: $0.name, detail: nil) }
    }
}

/// A drawing of the Settings rows, so the person knows what to look for.
/// A row's value is its switch; nil is a row that opens a page.
struct SettingsMock: View {
    var rows: [(title: String, on: Bool?)]
    var highlight: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                HStack {
                    Text(rows[index].title).font(.body)
                    Spacer()
                    if let on = rows[index].on {
                        Capsule().fill(on ? Brand.green : Color(uiColor: .systemGray4))
                            .frame(width: 51, height: 31)
                            .overlay(alignment: on ? .trailing : .leading) {
                                Circle().fill(.white).frame(width: 27, height: 27).padding(2)
                            }
                    } else {
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .overlay {
                    if index == highlight {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Brand.red, lineWidth: 2).padding(3)
                    }
                }
                if index < rows.count - 1 { Divider().padding(.leading, 16) }
            }
        }
        .background(Brand.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityHidden(true)
    }
}
