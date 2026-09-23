import AppKit
import Carbon

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lifetimeOwner = StrongLifetimeOwner<AppDelegate>()
    static var current: AppDelegate? { lifetimeOwner.instance }

    var menuBarController: MenuBarController?
    private var globalHotKey: GlobalHotKey?
    private var reopenPresentationGate = ReopenPresentationGate()
    private var openApplicationEventGate = OpenApplicationEventGate()

    private func installRecoveryAppleEventHandlers() {
        for route in RecoveryAppleEventRoute.allCases {
            let selector = switch route {
            case .openApplication:
                #selector(handleOpenApplicationAppleEvent(_:withReplyEvent:))
            case .reopenApplication:
                #selector(handleReopenAppleEvent(_:withReplyEvent:))
            }
            NSAppleEventManager.shared().setEventHandler(
                self,
                andSelector: selector,
                forEventClass: AEEventClass(kCoreEventClass),
                andEventID: route.eventID
            )
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LifecycleDiagnostics.emit(.applicationDidFinishLaunching)

        // NSApplication.delegate is weak, so the programmatic delegate needs
        // one explicit owner for the lifetime of this menu-bar agent.
        Self.lifetimeOwner.retain(self)
        NSApp.setActivationPolicy(.accessory)

        let preferences = PreferencesStore.shared
        let presentation = AppPresentation.initial(
            optionHeld: NSEvent.modifierFlags.contains(.option),
            onboardingComplete: preferences.didCompleteOnboarding
        )

        menuBarController = MenuBarController(
            preferences: PreferencesStore.shared,
            focus: FocusTimerController.shared,
            ticker: LocalTickerController.shared,
            compatibility: CompatibilityStore.shared,
            startupPresentation: presentation
        )
        LifecycleDiagnostics.emit(.menuBarControllerCreated)
        configureGlobalHotKey()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(shortcutChanged),
            name: .privateBarShortcutChanged,
            object: nil
        )
        present(
            presentation,
            showOptionalSettings: preferences.showSettingsOnLaunch,
            preservesRecoveryPreferences: false
        )
        // AppKit can replace application-event handlers after this delegate
        // callback returns. Retake the exact open/reopen routes on the next
        // main-loop turn, after the initial open event has drained.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.openApplicationEventGate.arm()
            self.installRecoveryAppleEventHandlers()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        openApplicationEventGate.disarm()
        for route in RecoveryAppleEventRoute.allCases {
            NSAppleEventManager.shared().removeEventHandler(
                forEventClass: AEEventClass(kCoreEventClass),
                andEventID: route.eventID
            )
        }
        Self.lifetimeOwner.release()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func activateForInternalInterface() {
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        presentReopenRecovery(source: "delegate")
        return true
    }

    @objc private func handleOpenApplicationAppleEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        let shouldRecover = openApplicationEventGate.shouldRecover
        guard shouldRecover else { return }
        presentReopenRecovery(source: "apple-event-open")
    }

    @objc private func handleReopenAppleEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        presentReopenRecovery(source: "apple-event")
    }

    private func presentReopenRecovery(source: String) {
        guard reopenPresentationGate.begin() else { return }
        let preferences = PreferencesStore.shared
        present(
            .reopen(onboardingComplete: preferences.didCompleteOnboarding),
            showOptionalSettings: true,
            preservesRecoveryPreferences: true
        )
        NSLog(
            "PrivateBar reopen recovery presented Settings; source=\(source) visible=\(SettingsWindowController.shared.window?.isVisible == true)"
        )
        LifecycleDiagnostics.emit(
            SettingsWindowController.shared.window?.isVisible == true
                ? .reopenSettingsVisible
                : .reopenSettingsNotVisible
        )
        DispatchQueue.main.async { [weak self] in
            self?.reopenPresentationGate.finish()
        }
    }

    @objc private func shortcutChanged() {
        configureGlobalHotKey()
    }

    private func configureGlobalHotKey() {
        globalHotKey = nil
        let preferences = PreferencesStore.shared
        guard let shortcut = preferences.shortcut else {
            preferences.setShortcutRegistrationStatus("No global shortcut configured")
            return
        }
        globalHotKey = GlobalHotKey(shortcut: shortcut) { [weak self] in
            self?.menuBarController?.toggle()
        }
        if globalHotKey == nil {
            preferences.setShortcutRegistrationStatus("Could not register \(shortcut.displayName) — it may be used by another app")
            NSLog("PrivateBar could not register global shortcut \(shortcut.displayName); it may be in use by another app")
        } else {
            preferences.setShortcutRegistrationStatus("Registered: \(shortcut.displayName)")
        }
    }

    private func present(
        _ presentation: AppPresentation,
        showOptionalSettings: Bool,
        preservesRecoveryPreferences: Bool
    ) {
        if presentation.requiresSafeReveal {
            if preservesRecoveryPreferences {
                menuBarController?.surfaceReachableInterface()
            } else {
                menuBarController?.revealEverythingSafely()
            }
        }

        switch presentation {
        case .setup, .recoverySetup:
            SettingsWindowController.shared.show(tab: .setup)
        case .recoveryGeneral:
            SettingsWindowController.shared.show(tab: .general)
        case .optionalSettings where showOptionalSettings:
            SettingsWindowController.shared.show(tab: .general)
        case .optionalSettings:
            break
        }
    }
}
