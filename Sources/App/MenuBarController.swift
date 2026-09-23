import AppKit
import Foundation

@MainActor
final class CompatibilityStore: ObservableObject {
    static let shared = CompatibilityStore()
    @Published var state: MenuBarCompatibility = .checking {
        didSet {
            NotificationCenter.default.post(name: .privateBarCompatibilityChanged, object: self)
        }
    }
}

@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let preferences: PreferencesStore
    private let focus: FocusTimerController
    private let ticker: LocalTickerController
    private let compatibility: CompatibilityStore

    private let controlItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let separatorItem = NSStatusBar.system.statusItem(withLength: CollapseGeometry.expandedLength)
    private var alwaysHiddenItem: NSStatusItem?
    private let focusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let tickerItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    private var collapseLength = CollapseGeometry.collapsedLength(screenWidths: NSScreen.screens.map { $0.frame.width })
    private var autoCollapseTimer: Timer?
    private var hoverMonitor: Any?
    private var hoverDwellTimer: Timer?
    private var autoCollapseGate = AutoCollapseGate()
    private var toggling = false
    private var mechanismChecked = false
    private var mechanismCheckAttempts = 0
    private var automaticConcealmentSuppressed = false
    private var focusWasActive = false

    var isCollapsed: Bool {
        separatorItem.length > CollapseGeometry.expandedLength + 1
    }

    init(
        preferences: PreferencesStore,
        focus: FocusTimerController,
        ticker: LocalTickerController,
        compatibility: CompatibilityStore,
        startupPresentation: AppPresentation
    ) {
        self.preferences = preferences
        self.focus = focus
        self.ticker = ticker
        self.compatibility = compatibility
        super.init()
        configureStatusItems()
        installObservers()
        applyPreferences()
        restoreOwnItems()

        if startupPresentation == .setup {
            expand()
        }
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        autoCollapseTimer?.invalidate()
        hoverDwellTimer?.invalidate()
        if let hoverMonitor { NSEvent.removeMonitor(hoverMonitor) }
    }

    func toggle() {
        guard !toggling else { return }
        toggling = true
        isCollapsed ? expand() : collapse()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.toggling = false
        }
    }

    func collapse() {
        guard preferences.didCompleteOnboarding else { return }
        switch separatorPlacement {
        case .safe:
            break
        case .unsafe:
            showPlacementWarning()
            scheduleAutoCollapseIfNeeded()
            return
        case .unavailable:
            restrictAutomaticConcealment(reason: "status-item placement geometry is unavailable")
            return
        }
        if automaticConcealmentSuppressed {
            automaticConcealmentSuppressed = false
            mechanismChecked = false
            mechanismCheckAttempts = 0
        }
        guard !isCollapsed else { return }
        recomputeCollapseLength()
        updateSeparatorVisibility()
        separatorItem.length = collapseLength
        updateControlAppearance()
        if preferences.useFullMenuBar {
            NSApp.setActivationPolicy(.accessory)
            NSApp.deactivate()
        }
        verifyMechanismIfNeeded()
    }

    func expand() {
        autoCollapseTimer?.invalidate()
        separatorItem.length = CollapseGeometry.expandedLength
        updateControlAppearance()
        scheduleAutoCollapseIfNeeded()
        if preferences.useFullMenuBar {
            NSApp.setActivationPolicy(.regular)
            AppDelegate.current?.activateForInternalInterface()
        }
    }

    func revealEverythingSafely() {
        preferences.separatorsHidden = false
        surfaceReachableInterface()
    }

    func surfaceReachableInterface() {
        restoreOwnItems()
        autoCollapseGate.snooze(for: 5 * 60, at: Date())
        separatorItem.length = CollapseGeometry.expandedLength
        alwaysHiddenItem?.length = CollapseGeometry.expandedLength
        updateControlAppearance()
        scheduleAutoCollapseIfNeeded()
    }

    func snoozeAutoCollapse() {
        autoCollapseGate.snooze(for: 5 * 60, at: Date())
        expand()
    }

    private func configureStatusItems() {
        controlItem.autosaveName = "privatebar.control"
        separatorItem.autosaveName = "privatebar.separator"
        focusItem.autosaveName = "privatebar.focus"
        tickerItem.autosaveName = "privatebar.ticker"

        if let button = controlItem.button {
            button.target = self
            button.action = #selector(controlPressed(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "PrivateBar — reveal or conceal menu bar items"
            button.setAccessibilityLabel("PrivateBar hidden items control")
            button.setAccessibilityHelp("Left-click toggles hidden items. Right-click opens commands. Option-click reveals separators.")
        }

        if let button = separatorItem.button {
            button.image = StatusItemArtwork.symbol("line.vertical", accessibilityDescription: "PrivateBar separator")
            button.imagePosition = .imageOnly
            button.toolTip = "Command-drag menu bar items across this separator"
            button.setAccessibilityLabel("PrivateBar hidden items separator")
        }
        separatorItem.menu = makeCoreMenu()

        updateFocusItem()
        updateTickerItem()
        updateControlAppearance()
    }

    private func installObservers() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(preferencesChanged), name: .privateBarPreferencesChanged, object: nil)
        center.addObserver(self, selector: #selector(focusChanged), name: .privateBarFocusChanged, object: nil)
        center.addObserver(self, selector: #selector(tickerChanged), name: .privateBarTickerChanged, object: nil)
        center.addObserver(self, selector: #selector(screenParametersChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(systemWoke), name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func applyPreferences() {
        configureAlwaysHiddenItem()
        configureHoverMonitor()
        updateSeparatorVisibility()
        updateFocusItem()
        updateTickerItem()
        separatorItem.menu = makeCoreMenu()
        scheduleAutoCollapseIfNeeded()
    }

    private func restoreOwnItems() {
        controlItem.isVisible = true
        separatorItem.isVisible = true
        focusItem.isVisible = preferences.showTimerWhenIdle || !focus.isIdle
        tickerItem.isVisible = preferences.tickerEnabled
        alwaysHiddenItem?.isVisible = true
    }

    private func configureAlwaysHiddenItem() {
        if preferences.alwaysHidden {
            guard alwaysHiddenItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: CollapseGeometry.expandedLength)
            item.autosaveName = "privatebar.alwaysHidden"
            item.button?.image = StatusItemArtwork.symbol("line.vertical", accessibilityDescription: "Always hidden separator")
            item.button?.appearsDisabled = true
            item.button?.toolTip = "Items beyond this separator stay hidden"
            item.button?.setAccessibilityLabel("PrivateBar always hidden separator")
            item.isVisible = true
            alwaysHiddenItem = item
        } else if let existing = alwaysHiddenItem {
            NSStatusBar.system.removeStatusItem(existing)
            alwaysHiddenItem = nil
        }
    }

    func testCollapseFromSetup() {
        switch separatorPlacement {
        case .safe:
            automaticConcealmentSuppressed = false
        case .unsafe:
            showPlacementWarning()
            return
        case .unavailable:
            restrictAutomaticConcealment(reason: "status-item placement geometry is unavailable during setup test")
            return
        }
        recomputeCollapseLength()
        updateSeparatorVisibility()
        separatorItem.length = collapseLength
        updateControlAppearance()
        verifyMechanismIfNeeded()
    }

    private func updateSeparatorVisibility() {
        if preferences.separatorsHidden {
            separatorItem.button?.image = nil
            if preferences.alwaysHidden {
                alwaysHiddenItem?.length = automaticConcealmentSuppressed
                    ? CollapseGeometry.expandedLength
                    : collapseLength
            }
        } else {
            separatorItem.button?.image = StatusItemArtwork.symbol("line.vertical", accessibilityDescription: "PrivateBar separator")
            alwaysHiddenItem?.length = CollapseGeometry.expandedLength
        }
    }

    private func configureHoverMonitor() {
        hoverDwellTimer?.invalidate()
        hoverDwellTimer = nil
        if let hoverMonitor {
            NSEvent.removeMonitor(hoverMonitor)
            self.hoverMonitor = nil
        }
        guard preferences.hoverToExpand else { return }
        hoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor in self?.handleHover() }
        }
    }

    private func handleHover() {
        guard isCollapsed, mouseIsInAnyMenuBar else {
            hoverDwellTimer?.invalidate()
            hoverDwellTimer = nil
            return
        }
        guard hoverDwellTimer == nil else { return }
        hoverDwellTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.hoverDwellTimer = nil
                if self.isCollapsed, self.mouseIsInAnyMenuBar {
                    self.expand()
                }
            }
        }
    }

    private var mouseIsInAnyMenuBar: Bool {
        CollapseGeometry.isPointInMenuBar(NSEvent.mouseLocation, screens: NSScreen.screens)
    }

    private var settingsWindowIsVisible: Bool {
        SettingsWindowController.shared.window?.isVisible ?? false
    }

    private var separatorPlacement: StatusItemPlacement {
        StatusItemPlacement.evaluate(
            controlX: controlItem.button?.window?.frame.minX,
            separatorX: separatorItem.button?.window?.frame.minX,
            rightToLeft: NSApp.userInterfaceLayoutDirection == .rightToLeft
        )
    }

    private func recomputeCollapseLength() {
        collapseLength = CollapseGeometry.collapsedLength(screenWidths: NSScreen.screens.map { $0.frame.width })
    }

    private func scheduleAutoCollapseIfNeeded() {
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        guard AutomaticCollapsePolicy.shouldSchedule(
            onboardingComplete: preferences.didCompleteOnboarding,
            enabled: preferences.autoCollapse,
            alreadyCollapsed: isCollapsed,
            compatibilitySuppressed: automaticConcealmentSuppressed
        ) else { return }

        let now = Date()
        let interval = autoCollapseGate.remainingSnooze(at: now) ?? preferences.autoCollapseDelay

        autoCollapseTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.preferences.autoCollapse else { return }
                if !self.autoCollapseGate.permitsAutomaticCollapse(at: Date())
                    || self.mouseIsInAnyMenuBar
                    || self.settingsWindowIsVisible {
                    self.scheduleAutoCollapseIfNeeded()
                } else {
                    self.attemptAutomaticCollapse()
                }
            }
        }
    }

    private func attemptAutomaticCollapse() {
        guard !automaticConcealmentSuppressed else { return }
        collapse()
    }

    private func verifyMechanismIfNeeded() {
        guard !mechanismChecked else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.isCollapsed else { return }
            self.mechanismCheckAttempts += 1
            guard let window = self.separatorItem.button?.window else {
                if self.mechanismCheckAttempts < 6 {
                    self.verifyMechanismIfNeeded()
                } else {
                    self.restrictAutomaticConcealment(reason: "requested=\(self.collapseLength) measured=unavailable")
                }
                return
            }
            self.mechanismChecked = true
            let requested = self.collapseLength
            let measured = window.frame.width
            let newMenuBarGeneration = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            if measured < requested * 0.5 {
                self.restrictAutomaticConcealment(reason: "requested=\(requested) measured=\(measured)")
            } else if newMenuBarGeneration {
                self.automaticConcealmentSuppressed = false
                self.compatibility.state = .unverifiedNewSystem
            } else {
                self.automaticConcealmentSuppressed = false
                self.compatibility.state = .supported
            }
            NSLog("PrivateBar compatibility: requested=\(requested) measured=\(measured) state=\(self.compatibility.state.title)")
        }
    }

    private func restrictAutomaticConcealment(reason: String) {
        automaticConcealmentSuppressed = true
        mechanismChecked = true
        autoCollapseTimer?.invalidate()
        autoCollapseTimer = nil
        restoreOwnItems()
        separatorItem.length = CollapseGeometry.expandedLength
        alwaysHiddenItem?.length = CollapseGeometry.expandedLength
        updateControlAppearance()
        compatibility.state = .restricted
        NSLog("PrivateBar compatibility restricted; everything remains reachable (\(reason))")
    }

    private func updateControlAppearance() {
        let rightToLeft = NSApp.userInterfaceLayoutDirection == .rightToLeft
        let symbol: String
        if isCollapsed {
            symbol = rightToLeft ? "chevron.right" : "chevron.left"
        } else {
            symbol = rightToLeft ? "chevron.left" : "chevron.right"
        }
        controlItem.button?.image = StatusItemArtwork.symbol(symbol, accessibilityDescription: isCollapsed ? "Reveal hidden items" : "Conceal hidden items")
        controlItem.button?.setAccessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        separatorItem.menu = makeCoreMenu()
    }

    private func updateFocusItem() {
        let visible = preferences.showTimerWhenIdle || !focus.isIdle
        focusItem.isVisible = visible
        guard visible, let button = focusItem.button else { return }
        button.image = StatusItemArtwork.progressRing(progress: focus.progress, state: focus.clock.state)
        button.imagePosition = .imageLeading
        button.title = focus.isIdle ? "" : " \(focus.displayText)"
        button.toolTip = focus.isIdle ? "PrivateBar focus timer" : "PrivateBar timer: \(focus.displayText)"
        button.setAccessibilityLabel("PrivateBar visual timer")
        button.setAccessibilityValue("\(focus.stateDescription), \(focus.displayText)")
        focusItem.menu = makeFocusMenu()
    }

    private func updateTickerItem() {
        let quote = ticker.currentQuote
        tickerItem.isVisible = preferences.tickerEnabled
        guard preferences.tickerEnabled, let button = tickerItem.button else { return }
        button.image = StatusItemArtwork.symbol("chart.line.uptrend.xyaxis", accessibilityDescription: "Local quote")
        button.imagePosition = .imageLeading
        button.title = quote.map { " \($0.menuBarText)" } ?? " Add quote"
        button.toolTip = quote?.accessibleSummary ?? "No local quotes yet — open settings to add one"
        button.setAccessibilityLabel("PrivateBar local quote snapshot")
        button.setAccessibilityValue(quote?.accessibleSummary ?? "No quote")
        tickerItem.menu = makeTickerMenu()
    }

    private func makeCoreMenu() -> NSMenu {
        let menu = NSMenu(title: "PrivateBar")
        menu.delegate = self
        menu.addItem(item(isCollapsed ? "Reveal Hidden Items" : "Conceal Hidden Items", action: #selector(toggleFromMenu), key: "h"))
        menu.addItem(item("Reveal Everything Safely", action: #selector(recoverFromMenu), key: "r"))
        menu.addItem(item("Snooze Auto-Collapse for 5 Minutes", action: #selector(snoozeFromMenu)))
        menu.addItem(.separator())

        let auto = item(preferences.autoCollapse ? "Disable Auto-Collapse" : "Enable Auto-Collapse", action: #selector(toggleAutoCollapse), key: "t")
        menu.addItem(auto)

        let focusMenu = makeFocusMenu()
        menu.setSubmenu(focusMenu, for: menu.addItem(withTitle: "Focus Timer", action: nil, keyEquivalent: ""))

        menu.addItem(.separator())
        menu.addItem(item("Settings…", action: #selector(openSettings), key: ","))
        menu.addItem(item("Quit PrivateBar", action: #selector(quit), key: "q"))
        return menu
    }

    private func makeFocusMenu() -> NSMenu {
        let menu = NSMenu(title: "Visual Timer")
        if !focus.isIdle {
            if focus.isRunning || focus.isPaused {
                menu.addItem(item(focus.isRunning ? "Pause" : "Resume", action: #selector(toggleTimerPause)))
            } else if focus.isCompleted {
                let completed = NSMenuItem(title: "Countdown complete", action: nil, keyEquivalent: "")
                completed.isEnabled = false
                menu.addItem(completed)
            }
            if focus.clock.mode == .countdown {
                menu.addItem(item("Add 5 Minutes", action: #selector(addFiveMinutes)))
            }
            menu.addItem(item(focus.isCompleted ? "Dismiss" : "Stop", action: #selector(stopTimer)))
        }
        if focus.canStartSession {
            menu.addItem(item("Start \(preferences.focusMinutes)-Minute Focus", action: #selector(startFocus)))
            menu.addItem(item("Start \(preferences.shortBreakMinutes)-Minute Break", action: #selector(startShortBreak)))
            menu.addItem(item("Start \(preferences.longBreakMinutes)-Minute Long Break", action: #selector(startLongBreak)))
            menu.addItem(item("Start Stopwatch", action: #selector(startStopwatch)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Timer Settings…", action: #selector(openFocusSettings)))
        return menu
    }

    private func makeTickerMenu() -> NSMenu {
        let menu = NSMenu(title: "Local Quotes")
        if let quote = ticker.currentQuote {
            let heading = NSMenuItem(title: quote.menuBarText, action: nil, keyEquivalent: "")
            heading.isEnabled = false
            menu.addItem(heading)
            if !quote.normalizedNote.isEmpty {
                let note = NSMenuItem(title: quote.normalizedNote, action: nil, keyEquivalent: "")
                note.isEnabled = false
                menu.addItem(note)
            }
            menu.addItem(.separator())
            menu.addItem(item("Next Quote", action: #selector(nextQuote), key: "n"))
        } else {
            let empty = NSMenuItem(title: "No local quote snapshots", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(item("Edit Local Quotes…", action: #selector(openQuoteSettings)))
        return menu
    }

    private func item(_ title: String, action: Selector, key: String = "") -> NSMenuItem {
        let result = NSMenuItem(title: title, action: action, keyEquivalent: key)
        result.target = self
        return result
    }

    private func showPlacementWarning() {
        let alert = NSAlert()
        alert.messageText = "Move the PrivateBar arrow to the right of its separator"
        alert.informativeText = "Hold Command and drag the arrow so the order is: hidden icons, separator, arrow. PrivateBar left everything expanded so no controls become unreachable."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open Setup")
        alert.runModal()
        SettingsWindowController.shared.show(tab: .setup)
    }

    @objc private func controlPressed(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            // Accessibility actions do not always provide NSApp.currentEvent.
            // Treat an eventless press as the primary action so VoiceOver users
            // can still reveal and conceal items.
            toggle()
            return
        }
        if event.modifierFlags.contains(.option) {
            preferences.separatorsHidden.toggle()
            if isCollapsed { expand() }
        } else if event.type == .rightMouseUp {
            let menu = makeCoreMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 5), in: sender)
        } else {
            toggle()
        }
    }

    @objc private func preferencesChanged() { applyPreferences() }
    @objc private func focusChanged() {
        let focusIsActive = !focus.isIdle
        let focusJustStarted = focusIsActive && !focusWasActive
        focusWasActive = focusIsActive
        updateFocusItem()
        if focusJustStarted,
           preferences.collapseWhenFocusStarts,
           !isCollapsed,
           preferences.didCompleteOnboarding {
            if autoCollapseGate.permitsAutomaticCollapse(at: Date()) {
                attemptAutomaticCollapse()
            } else {
                scheduleAutoCollapseIfNeeded()
            }
        }
    }
    @objc private func tickerChanged() { updateTickerItem() }
    @objc private func screenParametersChanged() {
        let wasCollapsed = isCollapsed
        mechanismChecked = false
        mechanismCheckAttempts = 0
        recomputeCollapseLength()
        if wasCollapsed { separatorItem.length = collapseLength }
        if preferences.separatorsHidden, preferences.alwaysHidden {
            alwaysHiddenItem?.length = automaticConcealmentSuppressed
                ? CollapseGeometry.expandedLength
                : collapseLength
        }
    }
    @objc private func systemWoke() {
        updateFocusItem()
        screenParametersChanged()
    }

    @objc private func toggleFromMenu() { toggle() }
    @objc private func recoverFromMenu() { revealEverythingSafely() }
    @objc private func snoozeFromMenu() { snoozeAutoCollapse() }
    @objc private func toggleAutoCollapse() { preferences.autoCollapse.toggle() }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func openFocusSettings() { SettingsWindowController.shared.show(tab: .focus) }
    @objc private func openQuoteSettings() { SettingsWindowController.shared.show(tab: .quotes) }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func startFocus() { focus.startFocus() }
    @objc private func startShortBreak() { focus.startShortBreak() }
    @objc private func startLongBreak() { focus.startLongBreak() }
    @objc private func startStopwatch() { focus.startStopwatch() }
    @objc private func toggleTimerPause() { focus.togglePause() }
    @objc private func addFiveMinutes() { focus.addFiveMinutes() }
    @objc private func stopTimer() { focus.stop() }
    @objc private func nextQuote() { ticker.showNext() }
}
