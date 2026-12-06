import SwiftUI

/// What the app can find out about the keyboard's setup.
@MainActor
final class KeyboardStatus: ObservableObject {
    static let bundleID = "com.banhtieu.nihongo.keyboard"

    @Published private(set) var isAdded = false
    /// nil until the keyboard has been opened once: only it can tell.
    @Published private(set) var fullAccess: Bool?
    /// The person says it is on, should the check ever miss it.
    @AppStorage("keyboardConfirmed") private var confirmed = false

    init() { refresh() }

    func refresh() {
        let keyboards = UserDefaults.standard.array(forKey: "AppleKeyboards") as? [String] ?? []
        isAdded = keyboards.contains { $0.hasPrefix(Self.bundleID) } || confirmed
        fullAccess = SharedKeychain.string("keyboardFullAccess").map { $0 == "1" }
    }

    func confirm() {
        confirmed = true
        refresh()
    }

    static func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
    }
}
