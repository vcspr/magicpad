import AppKit
import ApplicationServices
import MagicPadCore

setvbuf(stdout, nil, _IOLBF, 0)  // print each log line at once

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = Engine.shared
    private let status = AppStatus.shared
    private let defaults = UserDefaults.standard
    private let settingsWindow = SettingsWindow()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Maintenance: remove this copy's start-at-login entry, then quit.
        if CommandLine.arguments.contains("--forget-login") {
            AppStatus.shared.setStartsAtLogin(false)
            print("login item removed: \(!AppStatus.shared.startsAtLogin)")
            exit(0)
        }
        engine.logging = CommandLine.arguments.contains("--log")
        // Only the app bundle runs as the everyday MagicPad. A bare build (swift run, .build/...)
        // runs only in test mode, so a stray copy never runs beside the real one and moves the
        // pointer twice, and never adds itself to the login items.
        if Bundle.main.bundleIdentifier == nil && !engine.logging {
            print("MagicPad: run MagicPad.app (see build-app.sh), or add --log to test this build.")
            exit(0)
        }
        Prefs.registerDefaults()
        applySettings()

        // Start at login: on by default, set up once. After that the Settings window decides.
        if !engine.logging && !defaults.bool(forKey: Prefs.loginItemSetUp) {
            status.setStartsAtLogin(true)
            defaults.set(true, forKey: Prefs.loginItemSetUp)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "MagicPadStatusItem"  // keeps the spot you Cmd-drag it to
        statusItem.menu = menu
        engine.onMouseFound = { [weak self] found in
            DispatchQueue.main.async {
                self?.status.mouseFound = found
                self?.rebuildMenu()
            }
        }

        // Ask for Accessibility once. Without it macOS ignores the pointer moves and the scroll block.
        // (Not in --log mode: run from a terminal, the prompt would be about the terminal app.)
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: !engine.logging] as CFDictionary)

        engine.refreshDevices(force: true)
        engine.installTap()
        rebuildMenu()
        // In --log mode: report where the menu bar icon is, 3 s after launch. macOS can hide it
        // (it once stored a hide state for an old bundle ID), and this shows that at a glance.
        if engine.logging {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                guard let item = self?.statusItem else { return }
                let w = item.button?.window
                let shown = w?.occlusionState.contains(.visible) ?? false
                print("icon: frame=\(w?.frame ?? .zero) screen=\(w?.screen?.localizedName ?? "none") shown=\(shown)")
            }
        }
        if CommandLine.arguments.contains("--settings") {  // debug aid: open Settings at launch
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.openSettings() }
        }

        // Any change in the Settings window lands in UserDefaults: apply it at once.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.applySettings()
            self?.rebuildMenu()
        }
        // Every 5 s: notice a mouse that connected later, and a permission granted later.
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.engine.refreshDevices()
            self.engine.installTap()
            self.status.refresh()
            self.applySettings()  // picks up a change to the system scroll direction
            self.rebuildMenu()
        }
        // After sleep the mouse stops sending touches until it is restarted.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.engine.refreshDevices(force: true) }
        }
    }

    /// Opening MagicPad again (double-click in Finder, Spotlight) while it runs shows Settings.
    /// On a full menu bar the icon can hide behind the notch, so this is the way that always works.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if engine.logging { print("reopen: showing Settings") }
        openSettings()
        return false
    }

    private func applySettings() {
        engine.enabled = defaults.bool(forKey: Prefs.enabled)
        engine.ignoreBodyMove = defaults.bool(forKey: Prefs.ignoreBodyMove)
        engine.twoFingerClick = defaults.bool(forKey: Prefs.twoFingerClick)
        engine.settings = Prefs.touchSettings()
    }

    private func rebuildMenu() {
        let on = defaults.bool(forKey: Prefs.enabled)
        let symbol = on ? "magicmouse.fill" : "magicmouse"
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "MagicPad") {
            image.isTemplate = true
            statusItem.button?.image = image
            statusItem.button?.title = ""
        } else {
            statusItem.button?.title = on ? "MP" : "mp"
        }

        menu.removeAllItems()
        menu.addItem(item(on ? "MagicPad is on" : "MagicPad is off", nil))
        menu.addItem(item(status.mouseFound ? "Magic Mouse connected" : "No Magic Mouse found", nil))
        if !AXIsProcessTrusted() {
            menu.addItem(item("Needs Accessibility permission…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())
        menu.addItem(item(on ? "Turn Off" : "Turn On", #selector(toggle), key: "m"))
        menu.addItem(item("Settings…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Quit MagicPad", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector?, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = action == nil ? nil : self
        i.isEnabled = action != nil
        return i
    }

    @objc private func toggle() {
        defaults.set(!defaults.bool(forKey: Prefs.enabled), forKey: Prefs.enabled)  // the observer applies it
    }

    @objc private func openSettings() {
        if engine.logging { print("menu: Settings… clicked") }
        settingsWindow.show()
    }
    @objc private func openAccessibility() { Prefs.openAccessibilitySettings() }
    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
app.run()
