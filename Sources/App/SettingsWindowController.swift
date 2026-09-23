import AppKit
import SwiftUI

enum SettingsTab: Hashable {
    case setup
    case general
    case focus
    case quotes
    case privacy
    case about
}

@MainActor
final class SettingsNavigationStore: ObservableObject {
    static let shared = SettingsNavigationStore()
    @Published var selectedTab: SettingsTab = .setup
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private init() {
        let root = SettingsView()
            .environmentObject(PreferencesStore.shared)
            .environmentObject(FocusTimerController.shared)
            .environmentObject(CompatibilityStore.shared)
            .environmentObject(SettingsNavigationStore.shared)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "PrivateBar Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.setContentSize(NSSize(width: 790, height: 610))
        window.minSize = NSSize(width: 700, height: 540)
        window.center()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { SettingsNavigationStore.shared.selectedTab = tab }
        if let appDelegate = AppDelegate.current {
            appDelegate.activateForInternalInterface()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        showWindow(nil)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if !PreferencesStore.shared.useFullMenuBar {
            NSApp.setActivationPolicy(.accessory)
        }
    }
}
