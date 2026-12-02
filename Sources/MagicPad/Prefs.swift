import AppKit
import ApplicationServices
import Combine
import MagicPadCore
import ServiceManagement

/// Names of the saved settings (UserDefaults keys). The Settings window and the engine both read these.
enum Prefs {
    static let enabled = "enabled"
    static let pointerSpeed = "pointerSpeed"
    static let scrollSpeed = "scrollSpeed"
    static let flipY = "flipY"
    static let ignoreBodyMove = "ignoreBodyMove"
    static let tapToClick = "tapToClick"
    /// A press with two fingers on the mouse right-clicks.
    static let twoFingerClick = "twoFingerClick"
    /// Hidden: a quick two-finger tap right-clicks. Off: it clashes with touching to stop a glide.
    static let twoFingerTap = "twoFingerTap"
    /// Hidden: one-finger tap on the right half right-clicks. Kept for testing, not shown in Settings.
    static let rightHalfClick = "rightHalfClick"
    static let loginItemSetUp = "loginItemSetUp"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            enabled: true, pointerSpeed: 1.0, scrollSpeed: 1.0, flipY: false, ignoreBodyMove: true,
            tapToClick: true, twoFingerClick: true, twoFingerTap: false, rightHalfClick: false,
        ])
    }

    /// The touch settings, as the engine needs them.
    static func touchSettings() -> Settings {
        let d = UserDefaults.standard
        return Settings(pointerSpeed: d.double(forKey: pointerSpeed),
                        scrollSpeed: d.double(forKey: scrollSpeed),
                        naturalScroll: systemNaturalScroll(),
                        flipY: d.bool(forKey: flipY),
                        tapToClick: d.bool(forKey: tapToClick),
                        twoFingerTapRightClick: d.bool(forKey: twoFingerTap),
                        rightHalfClick: d.bool(forKey: rightHalfClick))
    }

    /// Follows System Settings > Mouse > Natural scrolling (on by default).
    static func systemNaturalScroll() -> Bool {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        return (global?["com.apple.swipescrolldirection"] as? Bool) ?? true
    }

    static func openAccessibilitySettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let u = URL(string: url) { NSWorkspace.shared.open(u) }
    }
}

/// Live facts the Settings window shows: is the mouse there, is permission granted, does it start at login.
final class AppStatus: ObservableObject {
    static let shared = AppStatus()

    @Published var mouseFound = false
    @Published var trusted = AXIsProcessTrusted()
    @Published var startsAtLogin = SMAppService.mainApp.status == .enabled

    func refresh() {
        let t = AXIsProcessTrusted()
        if t != trusted { trusted = t }
        let login = SMAppService.mainApp.status == .enabled
        if login != startsAtLogin { startsAtLogin = login }
    }

    func setStartsAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("MagicPad: login item change failed: \(error)")
        }
        refresh()
    }
}
