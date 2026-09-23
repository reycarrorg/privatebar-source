import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var focus: FocusTimerController
    @EnvironmentObject private var compatibility: CompatibilityStore
    @EnvironmentObject private var navigation: SettingsNavigationStore

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label(compatibility.state.title, systemImage: "menubar.rectangle")
                    .font(.callout)
                    .accessibilityLabel("Menu bar capability: \(compatibility.state.title)")
                Spacer()
                Button("Reveal Everything Safely") {
                    AppDelegate.current?.menuBarController?.revealEverythingSafely()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .help("Restore PrivateBar controls and pause automatic hiding for five minutes.")
            }
            TabView(selection: $navigation.selectedTab) {
            SetupSettingsView()
                .tabItem { Label("Setup", systemImage: "rectangle.3.group") }
                .tag(SettingsTab.setup)
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.general)
            FocusSettingsView()
                .tabItem { Label("Focus", systemImage: "timer") }
                .tag(SettingsTab.focus)
            QuoteSettingsView()
                .tabItem { Label("Local Quotes", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(SettingsTab.quotes)
            PrivacySettingsView()
                .tabItem { Label("Privacy", systemImage: "hand.raised.fill") }
                .tag(SettingsTab.privacy)
            AboutSettingsView()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
            }
        }
        .padding(20)
        .frame(minWidth: 700, minHeight: 540)
    }
}

private struct SetupSettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var compatibility: CompatibilityStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "eye.slash.circle.fill")
                        .font(.system(size: 44))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("A calmer menu bar, without surveillance")
                            .font(.title2.bold())
                        Text("PrivateBar runs as one sandboxed process. It has no network access, analytics, account, helper, Accessibility permission, or Screen Recording permission.")
                            .foregroundStyle(.secondary)
                    }
                }

                GroupBox("1. Place the controls") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Hold Command (⌘), then drag menu bar items into this order. Items to the left of the separator become the hidden group.")
                        MenuBarDiagram()
                        Text("Hidden apps   |   PrivateBar arrow   •   timer / local quote")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }

                GroupBox("2. Test recovery before automatic hiding") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Collapse once, then reveal again. PrivateBar refuses to collapse when its arrow appears to be on the unsafe side of the separator.")
                        HStack {
                            Button("Test Collapse") { AppDelegate.current?.menuBarController?.testCollapseFromSetup() }
                                .keyboardShortcut("h", modifiers: [.command, .shift])
                            Button("Reveal Everything Safely") { AppDelegate.current?.menuBarController?.revealEverythingSafely() }
                            Spacer()
                            Label(compatibility.state.title, systemImage: compatibilityIcon)
                                .foregroundStyle(compatibilityColor)
                        }
                        Text(compatibility.state.explanation)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }

                GroupBox("3. Finish") {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Automatic behavior stays disabled until setup is finished.")
                            Text("Option-launch PrivateBar at any time for recovery mode.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(preferences.didCompleteOnboarding ? "Setup Complete" : "Finish Setup") {
                            preferences.didCompleteOnboarding = true
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(preferences.didCompleteOnboarding)
                    }
                    .padding(8)
                }

                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    Label {
                        Text("macOS 27 changed the system menu bar. PrivateBar will test the classic hiding mechanism, but it will not request invasive permissions or claim success when the result cannot be verified. The timer and Local Quotes remain available.")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .padding(12)
                    .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding(4)
        }
    }

    private var compatibilityIcon: String {
        switch compatibility.state {
        case .supported: return "checkmark.circle.fill"
        case .checking: return "clock"
        case .unverifiedNewSystem: return "questionmark.circle.fill"
        case .restricted: return "exclamationmark.triangle.fill"
        }
    }

    private var compatibilityColor: Color {
        switch compatibility.state {
        case .supported: return .green
        case .checking: return .secondary
        case .unverifiedNewSystem: return .orange
        case .restricted: return .red
        }
    }
}

private struct MenuBarDiagram: View {
    var body: some View {
        HStack(spacing: 10) {
            Group {
                Image(systemName: "bolt.fill")
                Image(systemName: "cloud.fill")
                Image(systemName: "speaker.wave.2.fill")
            }
            .foregroundStyle(.secondary)
            Divider().frame(height: 24)
            Image(systemName: "chevron.right")
                .font(.headline)
            Spacer(minLength: 20)
            Image(systemName: "timer")
            Text("25:00").monospacedDigit()
            Image(systemName: "chart.line.uptrend.xyaxis")
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
        .background(.bar, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.quaternary))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example menu bar: hidden icons, separator, reveal arrow, timer, and local quote")
    }
}

private struct GeneralSettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore

    var body: some View {
        Form {
            Section("Startup") {
                Toggle("Start PrivateBar when I log in", isOn: $preferences.launchAtLogin)
                Text(preferences.loginItemStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Show Settings when PrivateBar launches", isOn: $preferences.showSettingsOnLaunch)
            }

            Section("Hidden items") {
                Toggle("Automatically conceal hidden items", isOn: $preferences.autoCollapse)
                HStack {
                    Text("Auto-collapse delay")
                    Spacer()
                    Stepper(value: $preferences.autoCollapseDelay, in: 1...120, step: 1) {
                        Text("\(Int(preferences.autoCollapseDelay)) seconds")
                            .monospacedDigit()
                    }
                }
                Toggle("Reveal after hovering for half a second", isOn: $preferences.hoverToExpand)
                Text("When enabled, a global mouse-move monitor checks only whether the pointer is in the menu bar. It does not retain coordinates or request Accessibility access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Enable an always-hidden section", isOn: $preferences.alwaysHidden)
                Text("Avoid placing critical controls beyond the always-hidden separator. Use Reveal Everything Safely if anything becomes difficult to reach.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Use the full menu bar while expanded", isOn: $preferences.useFullMenuBar)
            }

            Section("Global shortcut") {
                HStack {
                    Text("Reveal or conceal")
                    Spacer()
                    ShortcutRecorderView(shortcut: $preferences.shortcut)
                        .frame(width: 150, height: 28)
                }
                Text("Click the recorder, type a shortcut containing a modifier, or press Delete to clear it. Registration uses the system hot-key API rather than general keyboard monitoring.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(preferences.shortcutRegistrationStatus)
                    .font(.caption)
                    .foregroundStyle(preferences.shortcutRegistrationStatus.hasPrefix("Could not") ? Color.orange : Color.secondary)
            }

            Section("Recovery") {
                HStack {
                    Button("Reveal Everything Safely") { AppDelegate.current?.menuBarController?.revealEverythingSafely() }
                    Button("Return to Setup") { SettingsNavigationStore.shared.selectedTab = .setup }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct FocusSettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @EnvironmentObject private var focus: FocusTimerController

    var body: some View {
        Form {
            Section("Visual timer") {
                HStack(spacing: 14) {
                    Image(systemName: focus.isPaused ? "pause.circle.fill" : "timer.circle.fill")
                        .font(.system(size: 34))
                        .symbolRenderingMode(.hierarchical)
                        .accessibilityHidden(true)
                    Text(focus.isIdle ? "Ready" : focus.displayText)
                        .font(.system(.title, design: .rounded).monospacedDigit().bold())
                        .accessibilityLabel("\(focus.stateDescription), \(focus.displayText)")
                    Spacer()
                    if !focus.isIdle {
                        if focus.isRunning || focus.isPaused {
                            Button(focus.isRunning ? "Pause" : "Resume") { focus.togglePause() }
                        }
                        if focus.clock.mode == .countdown {
                            Button("+5 min") { focus.addFiveMinutes() }
                        }
                        Button(focus.isCompleted ? "Dismiss" : "Stop") { focus.stop() }
                    }
                }
                Text(focus.stateDescription).foregroundStyle(.secondary)
                if focus.clock.mode == .countdown && !focus.isIdle {
                    ProgressView(value: focus.progress)
                        .accessibilityLabel("Countdown progress")
                        .accessibilityValue("\(Int(focus.progress * 100)) percent complete")
                }
                HStack {
                    Button("Start Focus") { focus.startFocus() }
                    Button("Short Break") { focus.startShortBreak() }
                    Button("Long Break") { focus.startLongBreak() }
                    Button("Stopwatch") { focus.startStopwatch() }
                }
                .disabled(!focus.canStartSession)
                if !focus.canStartSession {
                    Text("Your current session is protected. Stop it before starting a different timer.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Presets") {
                minuteStepper("Focus", value: $preferences.focusMinutes, range: 1...180)
                minuteStepper("Short break", value: $preferences.shortBreakMinutes, range: 1...60)
                minuteStepper("Long break", value: $preferences.longBreakMinutes, range: 1...120)
            }

            Section("Behavior") {
                Toggle("Keep the timer item visible while idle", isOn: $preferences.showTimerWhenIdle)
                Toggle("Conceal hidden icons when a timer starts", isOn: $preferences.collapseWhenFocusStarts)
                Toggle("Play a local sound when a countdown finishes", isOn: $preferences.playCompletionSound)
                Text("PrivateBar does not request notification permission. The timer derives from dates, so sleep and wake do not make it drift.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func minuteStepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Stepper(value: value, in: range) {
                Text("\(value.wrappedValue) min").monospacedDigit()
            }
        }
    }
}

private struct QuoteSettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Local Quotes")
                        .font(.title2.bold())
                    Text("A rotating menu-bar snapshot you update yourself. PrivateBar never fetches prices and never labels them live.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Show in menu bar", isOn: $preferences.tickerEnabled)
                    .toggleStyle(.switch)
            }

            HStack {
                Stepper(value: $preferences.tickerRotationSeconds, in: 2...60, step: 1) {
                    Text("Rotate every \(Int(preferences.tickerRotationSeconds)) seconds")
                }
                Spacer()
                Text("Stored only in this app’s UserDefaults")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach($preferences.tickerQuotes) { $quote in
                        HStack(alignment: .top, spacing: 8) {
                            TextField("Symbol", text: $quote.symbol)
                                .frame(width: 86)
                            TextField("Price / value", text: $quote.value)
                                .frame(width: 140)
                            TextField("Change", text: $quote.change)
                                .frame(width: 110)
                            TextField("Note or timestamp", text: $quote.note)
                            Button(role: .destructive) {
                                preferences.tickerQuotes.removeAll { $0.id == quote.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Delete \(quote.normalizedSymbol.isEmpty ? "quote" : quote.normalizedSymbol)")
                        }
                        .padding(10)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
                    }
                }
            }

            HStack {
                Button {
                    guard preferences.tickerQuotes.count < 20 else { return }
                    preferences.tickerQuotes.append(TickerQuote())
                } label: {
                    Label("Add Local Quote", systemImage: "plus")
                }
                .disabled(preferences.tickerQuotes.count >= 20)
                Spacer()
                if preferences.tickerQuotes.isEmpty {
                    Text("Try: AAPL   230.15   +1.2%   Updated 2:31 PM")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
    }
}

private struct PrivacySettingsView: View {
    @EnvironmentObject private var preferences: PreferencesStore
    @State private var confirmingReset = false
    @State private var confirmingQuoteClear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 40))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Offline by construction")
                            .font(.title2.bold())
                        Text("The signed app is sandboxed without a network entitlement. There is no updater, telemetry SDK, web view, account, or remote service.")
                            .foregroundStyle(.secondary)
                    }
                }

                GroupBox("Capability ledger") {
                    VStack(spacing: 0) {
                        capability("Network client / server", value: "Not granted", icon: "wifi.slash", color: .green)
                        Divider()
                        capability("Analytics and telemetry", value: "None", icon: "waveform.path.ecg.rectangle", color: .green)
                        Divider()
                        capability("Files and folders", value: "Not granted", icon: "folder.badge.minus", color: .green)
                        Divider()
                        capability("Accessibility / Screen Recording", value: "Not requested", icon: "eye.slash", color: .green)
                        Divider()
                        capability("Camera / microphone / location", value: "Not requested", icon: "sensor.tag.radiowaves.forward.slash", color: .green)
                        Divider()
                        capability("Local storage", value: "Preferences and quote text only", icon: "internaldrive", color: .blue)
                        Divider()
                        capability("Pointer movement", value: preferences.hoverToExpand ? "Opt-in menu-bar check enabled" : "Off", icon: "cursorarrow.motionlines", color: preferences.hoverToExpand ? .orange : .green)
                        Divider()
                        capability("Launch at login", value: preferences.launchAtLogin ? "User enabled" : "Off", icon: "power", color: preferences.launchAtLogin ? .orange : .green)
                    }
                    .padding(6)
                }

                GroupBox("Local data controls") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("PrivateBar stores preferences and up to 20 manually entered quote cards in the app’s private preferences domain. It does not read the clipboard or scan folders.")
                        HStack {
                            Button("Clear Local Quotes", role: .destructive) { confirmingQuoteClear = true }
                            Button("Reset All PrivateBar Data…", role: .destructive) { confirmingReset = true }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                }

                Text("Privacy proof is included in PRIVACY.md. The project’s audit script rejects network entitlements, networking APIs, telemetry frameworks, helpers, and shell execution.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(4)
        }
        .alert("Clear all local quote text?", isPresented: $confirmingQuoteClear) {
            Button("Cancel", role: .cancel) { }
            Button("Clear Quotes", role: .destructive) { preferences.tickerQuotes = [] }
        } message: {
            Text("This removes only the quote cards stored by PrivateBar. It does not affect files or other apps.")
        }
        .alert("Reset PrivateBar?", isPresented: $confirmingReset) {
            Button("Cancel", role: .cancel) { }
            Button("Reset Local Data", role: .destructive) { preferences.resetAllSettings() }
        } message: {
            Text("This clears PrivateBar’s preferences and local quote cards and disables its login item. It does not move, delete, or change any other app.")
        }
    }

    private func capability(_ name: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 22)
                .foregroundStyle(color)
            Text(name)
            Spacer()
            Text(value)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 7)
    }
}

private struct AboutSettingsView: View {
    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "eye.slash.circle.fill")
                .font(.system(size: 72))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
            Text("PrivateBar")
                .font(.largeTitle.bold())
            Text(version)
                .foregroundStyle(.secondary)
            Text("An offline-first menu bar organizer with a visual timer and local quote snapshots.")
                .multilineTextAlignment(.center)

            GroupBox("Open-source attribution") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("PrivateBar’s menu-hiding behavior is derived from Hidden Bar by Dwarves Foundation, used under the MIT License.")
                    Text("Copyright © 2019 Dwarves Foundation\nCopyright © 2026 PrivateBar contributors")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("The full license and third-party notice are included with the source and distribution.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 500, alignment: .leading)
                .padding(8)
            }

            Spacer()
            Text("No network access • No analytics • No invasive permissions")
                .font(.caption.bold())
                .foregroundStyle(.green)
        }
        .padding(24)
    }
}
