import SwiftUI

@main
struct NihongoApp: App {
    @StateObject private var store = ProStore.shared
    @StateObject private var keyboard = KeyboardStatus()
    @AppStorage("onboardingDone") private var onboardingDone = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        GlossLanguage.publishSetting()
        AppPrompts.noteLaunch()
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if onboardingDone {
                    MainTabs()
                } else {
                    OnboardingView {
                        AppPrompts.onboardingFinished()
                        onboardingDone = true
                    }
                }
            }
            .environmentObject(store)
            .environmentObject(keyboard)
            .tint(Brand.red)
            .reviewPrompt()
            .onChange(of: scenePhase) { phase in
                guard phase == .active else { return }
                keyboard.refresh()
                Task { await store.refresh() }
            }
        }
    }
}

enum AppTab: Hashable { case home, dictionary, grammar, settings }

struct MainTabs: View {
    @State private var tab = AppTab.home
    @State private var showPlans = false
    @EnvironmentObject private var store: ProStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $tab) {
            HomeView(tab: $tab).tabItem { Label(Loc("Trang chủ", "Home"), systemImage: "keyboard") }.tag(AppTab.home)
            DictionaryView().tabItem { Label(Loc("Từ điển", "Dictionary"), systemImage: "character.book.closed") }.tag(AppTab.dictionary)
            GrammarView().tabItem { Label(Loc("Ngữ pháp", "Grammar"), systemImage: "text.badge.checkmark") }.tag(AppTab.grammar)
            SettingsView().tabItem { Label(Loc("Cài đặt", "Settings"), systemImage: "gearshape") }.tag(AppTab.settings)
        }
        .sheet(isPresented: $showPlans) { PlansView() }
        .onAppear(perform: offerPro)
        .onChange(of: scenePhase) { phase in
            if phase == .active { offerPro() }
        }
    }

    /// Pro once after onboarding, and once more when the keyboard is in real use.
    private func offerPro() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            guard !showPlans, AppPrompts.takePaywall(isPro: store.isPro) else { return }
            showPlans = true
        }
    }
}
