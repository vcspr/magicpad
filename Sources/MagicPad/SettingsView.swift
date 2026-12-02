import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var status: AppStatus

    @AppStorage(Prefs.enabled) private var enabled = true
    @AppStorage(Prefs.pointerSpeed) private var pointerSpeed = 1.0
    @AppStorage(Prefs.scrollSpeed) private var scrollSpeed = 1.0
    @AppStorage(Prefs.ignoreBodyMove) private var ignoreBodyMove = true
    @AppStorage(Prefs.flipY) private var flipY = false
    @AppStorage(Prefs.tapToClick) private var tapToClick = true
    @AppStorage(Prefs.twoFingerClick) private var twoFingerClick = true

    var body: some View {
        Form {
            Section {
                Toggle("Turn on MagicPad", isOn: $enabled)
                Toggle("Start at login", isOn: Binding(get: { status.startsAtLogin },
                                                       set: { status.setStartsAtLogin($0) }))
                LabeledContent("Magic Mouse") {
                    StatusLabel(ok: status.mouseFound, okText: "Connected", badText: "Not found")
                }
                LabeledContent("Accessibility") {
                    if status.trusted {
                        StatusLabel(ok: true, okText: "Allowed", badText: "")
                    } else {
                        Button("Allow…") { Prefs.openAccessibilitySettings() }
                    }
                }
            }

            Section {
                SpeedSlider(title: "Pointer speed", value: $pointerSpeed)
                Toggle(isOn: $ignoreBodyMove) {
                    Text("Ignore mouse movement")
                    Text("Only your finger moves the pointer. Moving the mouse itself does nothing.")
                }
                Toggle("Flip up and down", isOn: $flipY)
            } header: {
                Text("Pointer")
            }

            Section {
                SpeedSlider(title: "Scroll speed", value: $scrollSpeed)
                LabeledContent("Direction") {
                    Text(Prefs.systemNaturalScroll() ? "Natural" : "Standard").foregroundStyle(.secondary)
                }
            } header: {
                Text("Scrolling (two fingers)")
            } footer: {
                Text("Direction follows System Settings › Mouse › Natural scrolling.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Tap to click", isOn: $tapToClick)
                Toggle(isOn: $twoFingerClick) {
                    Text("Click with two fingers to right-click")
                    Text("Press the mouse down with two fingers on it, like a trackpad.")
                }
            } header: {
                Text("Clicking")
            }

            Section {
                LabeledContent("Version", value: appVersion)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

private struct SpeedSlider: View {
    let title: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
            Slider(value: $value, in: 0.4...2.5) {
                EmptyView()
            } minimumValueLabel: {
                Image(systemName: "tortoise").foregroundStyle(.secondary)
            } maximumValueLabel: {
                Image(systemName: "hare").foregroundStyle(.secondary)
            }
        }
    }
}

private struct StatusLabel: View {
    let ok: Bool
    let okText: String
    let badText: String

    var body: some View {
        Label(ok ? okText : badText, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(ok ? Color.green : Color.orange)
    }
}

/// Opens one Settings window and reuses it.
final class SettingsWindow {
    private var window: NSWindow?

    func show() {
        if Engine.shared.logging { print("settings: show() called, window exists: \(window != nil)") }
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(status: AppStatus.shared))
            let w = NSWindow(contentViewController: host)
            w.title = "MagicPad Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            // SwiftUI sizes the window only after it shows, so it starts 1 px wide and centers wrong.
            // Give it its real size first.
            w.setContentSize(NSSize(width: 440, height: 800))
            window = w
        }
        guard let window else { return }
        if !window.isVisible { center(window, onScreenWith: NSEvent.mouseLocation) }
        AppStatus.shared.refresh()
        NSApp.activate()  // a menu bar app must bring itself forward, or the window opens behind others
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        if Engine.shared.logging {
            print("settings: frame=\(window.frame) screen=\(window.screen?.frame ?? .zero) appActive=\(NSApp.isActive)")
        }
    }

    /// Opens the window in the middle of the screen you are using (the one with the pointer).
    private func center(_ window: NSWindow, onScreenWith point: NSPoint) {
        let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
        guard let area = screen?.visibleFrame else { window.center(); return }
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2,
                                      y: max(area.minY, area.midY - size.height / 2)))
    }
}
