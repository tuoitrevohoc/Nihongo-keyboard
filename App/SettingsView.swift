import SwiftUI
import Translation

struct SettingsView: View {
    @EnvironmentObject private var store: ProStore
    @EnvironmentObject private var keyboard: KeyboardStatus
    @State private var meaningLanguage = GlossLanguage.setting
    @State private var showPlans = false
    @State private var showSetup = false
    #if DEBUG
    @State private var testPro = !NihongoPro.debugFreeTier
    #endif

    var body: some View {
        NavigationStack {
            List {
                pro
                Section {
                    Picker(Loc("Ngôn ngữ nghĩa", "Meaning language"), selection: $meaningLanguage) {
                        ForEach(MeaningLanguageOption.all) { Text($0.title).tag($0.id) }
                    }
                    .onChange(of: meaningLanguage) { GlossLanguage.setting = $0 }
                } header: {
                    Text(Loc("Ngôn ngữ", "Language"))
                } footer: {
                    Text(Loc("Nghĩa của từ tiếng Nhật trên bàn phím, trong từ điển và phần ngữ pháp. Từ điển JMdict có nghĩa tiếng Anh, Đức, Pháp, Tây Ban Nha và Nga; các ngôn ngữ khác hiện nghĩa tiếng Anh, còn ngữ pháp và giao diện thì theo ngôn ngữ bạn chọn.",
                           "Used for meanings on the keyboard, in the dictionary and in grammar notes. JMdict has meanings in English, German, French, Spanish and Russian; other languages show the English meaning, with grammar notes and the app in your language."))
                }
                if store.isPro {
                    TranslationSettings(language: meaningLanguage == "auto" ? GlossLanguage.device
                                        : GlossLanguage(rawValue: meaningLanguage) ?? .english)
                }
                Section(Loc("Bàn phím", "Keyboard")) {
                    status(Loc("Đã thêm bàn phím", "Keyboard added"), keyboard.isAdded ? Loc("Rồi", "Yes") : Loc("Chưa", "No"))
                    status(Loc("Truy cập đầy đủ", "Full Access"),
                           keyboard.fullAccess.map { $0 ? Loc("Đã bật", "On") : Loc("Đang tắt", "Off") } ?? Loc("Chưa rõ", "Unknown"))
                    Button(Loc("Mở Cài đặt iPhone", "Open iPhone Settings")) { KeyboardStatus.openSettings() }
                    Button(Loc("Xem lại hướng dẫn cài đặt", "Show the setup guide")) { showSetup = true }
                }
                Section {
                    Text(Loc("Nihongo xử lý mọi thứ trên iPhone và không gửi những gì bạn gõ đi đâu cả.",
                           "Nihongo does everything on the iPhone and never sends what you type anywhere."))
                        .font(.subheadline)
                    NavigationLink(Loc("Giới thiệu và nguồn dữ liệu", "About and data sources")) { AboutView() }
                } header: {
                    Text(Loc("Quyền riêng tư", "Privacy"))
                }
                #if DEBUG
                Section {
                    Toggle(Loc("Thử Nihongo Pro", "Test Nihongo Pro"), isOn: $testPro)
                        .onChange(of: testPro) { value in
                            NihongoPro.debugFreeTier = !value
                            Task { await store.refresh() }
                        }
                } header: {
                    Text(Loc("Chỉ bản phát triển", "Development builds only"))
                } footer: {
                    Text(Loc("Bật là dùng Pro, tắt là bản miễn phí. Bàn phím đổi theo sau khoảng 10 giây.",
                           "On is Pro, off is the free tier. The keyboard follows within about 10 seconds."))
                }
                #endif
            }
            .navigationTitle(Loc("Cài đặt", "Settings"))
            #if DEBUG
            .onChange(of: store.isPro) { testPro = $0 }
            #endif
            .sheet(isPresented: $showPlans) { PlansView() }
            .fullScreenCover(isPresented: $showSetup) { OnboardingView { showSetup = false } }
        }
    }

    private func status(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var pro: some View {
        Section {
            if store.isPro {
                HStack(spacing: 12) {
                    IconTile(symbol: "checkmark.seal.fill")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Nihongo Pro").font(.headline)
                        Text(store.isLifetime ? Loc("Đã mua vĩnh viễn", "Lifetime") : Loc("Đang hoạt động", "Active"))
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if store.isSubscribed, let url = URL(string: "https://apps.apple.com/account/subscriptions") {
                    Link(Loc("Quản lý gói", "Manage subscription"), destination: url)
                }
            } else {
                LockedRow(title: "Nihongo Pro", detail: Loc("Dịch cả câu, kiểm tra bằng AI, cách nói tự nhiên.",
                                                         "Sentence translation, AI checks, natural phrasing.")) { showPlans = true }
                Button(Loc("Khôi phục giao dịch", "Restore purchases")) { Task { await store.restore() } }
                    .disabled(store.busy)
            }
        }
        .alert(Loc("Nihongo Pro", "Nihongo Pro"), isPresented: Binding(get: { store.message != nil && !showPlans },
                                                                  set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.message ?? "")
        }
    }
}

/// Status of the Japanese → meaning-language translation pair, with a button
/// that downloads it. The keyboard can only use installed languages.
struct TranslationSettings: View {
    var language: GlossLanguage
    @State private var status = "…"
    @State private var downloading = false

    var body: some View {
        Section {
            HStack {
                Text(Loc("Dịch câu", "Sentence translation"))
                Spacer()
                Text(label).foregroundStyle(.secondary)
            }
            if status == "supported" {
                if #available(iOS 18.0, *) {
                    TranslationDownloadButton(language: language, downloading: $downloading) {
                        Task { status = await SentenceTranslator.status(language) }
                    }
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text(Loc("Dòng trên bàn phím dịch cả câu đang gõ bằng Apple Translation, ngay trên máy. Khi chưa tải ngôn ngữ, bàn phím hiện nghĩa của từ cuối.",
                       "The keyboard's top line translates the sentence being typed with Apple Translation, on the device. Until the languages are downloaded it shows the last word's meaning."))
                Text(Loc("Ô Dịch trên bàn phím đổi dòng bạn vừa viết bằng bàn phím khác sang tiếng Nhật.",
                       "The keyboard's Translate tile turns the line you wrote with another keyboard into Japanese."))
            }
        }
        .task(id: language) { status = await SentenceTranslator.status(language) }
    }

    private var label: String {
        switch status {
        case "installed": return Loc("Đã sẵn sàng", "Ready")
        case "supported": return downloading ? Loc("Đang tải…", "Downloading…") : Loc("Chưa tải", "Not downloaded")
        case "unsupported": return Loc("Không hỗ trợ", "Not supported")
        default: return "…"
        }
    }
}

@available(iOS 18.0, *)
struct TranslationDownloadButton: View {
    var language: GlossLanguage
    @Binding var downloading: Bool
    var done: () -> Void
    @State private var configuration: TranslationSession.Configuration?

    var body: some View {
        Button(Loc("Tải ngôn ngữ dịch", "Download translation languages")) {
            downloading = true
            configuration = Self.configuration(SentenceTranslator.Pair(language: language, toJapanese: false))
        }
        .disabled(downloading)
        .translationTask(configuration) { session in
            try? await session.prepareTranslation()
            // Then the other way, for the keyboard's Translate tile, if
            // iOS still wants something for it.
            let reverse = SentenceTranslator.Pair(language: language, toJapanese: true)
            let firstPass = await MainActor.run { configuration?.source != reverse.source }
            var needsReverse = false
            if firstPass { needsReverse = await SentenceTranslator.status(reverse) == "supported" }
            await MainActor.run {
                if needsReverse {
                    configuration = Self.configuration(reverse)
                } else {
                    downloading = false
                    done()
                }
            }
        }
    }

    private static func configuration(_ pair: SentenceTranslator.Pair) -> TranslationSession.Configuration {
        TranslationSession.Configuration(source: pair.source, target: pair.target)
    }
}
