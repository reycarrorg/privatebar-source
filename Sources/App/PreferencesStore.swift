import Foundation
import Combine

@MainActor
final class PreferencesStore: ObservableObject {

    private enum Key {
        static let launchAtLogin = "launchAtLogin"
        static let showSettingsOnLaunch = "showSettingsOnLaunch"
        static let autoCollapse = "autoCollapse"
        static let autoCollapseDelay = "autoCollapseDelay"
        static let alwaysHidden = "alwaysHidden"
        static let separatorsHidden = "separatorsHidden"
        static let hoverToExpand = "hoverToExpand"
        static let useFullMenuBar = "useFullMenuBar"
        static let shortcut = "shortcut"
        static let focusMinutes = "focusMinutes"
        static let shortBreakMinutes = "shortBreakMinutes"
        static let longBreakMinutes = "longBreakMinutes"
        static let showTimerWhenIdle = "showTimerWhenIdle"
        static let playCompletionSound = "playCompletionSound"
        static let collapseWhenFocusStarts = "collapseWhenFocusStarts"
        static let tickerEnabled = "tickerEnabled"
        static let tickerRotationSeconds = "tickerRotationSeconds"
        static let tickerQuotes = "tickerQuotes"
        static let didCompleteOnboarding = "didCompleteOnboarding"
    }

    private let defaults: any PreferencesBacking
    private let loginItem: any LoginItemManaging
    private let notifications: NotificationCenter
    private var isLoading = true

    @Published var launchAtLogin: Bool { didSet { save(Key.launchAtLogin, launchAtLogin); updateLoginItem() } }
    @Published var showSettingsOnLaunch: Bool { didSet { save(Key.showSettingsOnLaunch, showSettingsOnLaunch) } }
    @Published var autoCollapse: Bool { didSet { save(Key.autoCollapse, autoCollapse) } }
    @Published var autoCollapseDelay: Double {
        didSet {
            let normalized = bounded(autoCollapseDelay, 1...120)
            if autoCollapseDelay != normalized { autoCollapseDelay = normalized }
            save(Key.autoCollapseDelay, normalized)
        }
    }
    @Published var alwaysHidden: Bool { didSet { save(Key.alwaysHidden, alwaysHidden) } }
    @Published var separatorsHidden: Bool { didSet { save(Key.separatorsHidden, separatorsHidden) } }
    @Published var hoverToExpand: Bool { didSet { save(Key.hoverToExpand, hoverToExpand) } }
    @Published var useFullMenuBar: Bool { didSet { save(Key.useFullMenuBar, useFullMenuBar) } }
    @Published var shortcut: KeyboardShortcut? {
        didSet {
            guard !isLoading else { return }
            saveCodable(Key.shortcut, shortcut)
            post(.privateBarShortcutChanged)
        }
    }
    @Published private(set) var shortcutRegistrationStatus = "Checking shortcut…"

    @Published var focusMinutes: Int {
        didSet {
            let normalized = bounded(focusMinutes, 1...180)
            if focusMinutes != normalized { focusMinutes = normalized }
            save(Key.focusMinutes, normalized)
        }
    }
    @Published var shortBreakMinutes: Int {
        didSet {
            let normalized = bounded(shortBreakMinutes, 1...60)
            if shortBreakMinutes != normalized { shortBreakMinutes = normalized }
            save(Key.shortBreakMinutes, normalized)
        }
    }
    @Published var longBreakMinutes: Int {
        didSet {
            let normalized = bounded(longBreakMinutes, 1...120)
            if longBreakMinutes != normalized { longBreakMinutes = normalized }
            save(Key.longBreakMinutes, normalized)
        }
    }
    @Published var showTimerWhenIdle: Bool { didSet { save(Key.showTimerWhenIdle, showTimerWhenIdle); post(.privateBarFocusChanged) } }
    @Published var playCompletionSound: Bool { didSet { save(Key.playCompletionSound, playCompletionSound) } }
    @Published var collapseWhenFocusStarts: Bool { didSet { save(Key.collapseWhenFocusStarts, collapseWhenFocusStarts) } }

    @Published var tickerEnabled: Bool { didSet { save(Key.tickerEnabled, tickerEnabled); post(.privateBarTickerChanged) } }
    @Published var tickerRotationSeconds: Double {
        didSet {
            let normalized = bounded(tickerRotationSeconds, 2...60)
            if tickerRotationSeconds != normalized { tickerRotationSeconds = normalized }
            save(Key.tickerRotationSeconds, normalized)
            post(.privateBarTickerChanged)
        }
    }
    @Published var tickerQuotes: [TickerQuote] {
        didSet {
            guard !isLoading else { return }
            let normalized = Array(tickerQuotes.prefix(20)).map(\.normalizedForStorage)
            if tickerQuotes != normalized {
                tickerQuotes = normalized
            }
            saveCodable(Key.tickerQuotes, normalized)
            post(.privateBarTickerChanged)
        }
    }
    @Published var didCompleteOnboarding: Bool { didSet { save(Key.didCompleteOnboarding, didCompleteOnboarding) } }

    init(defaults: any PreferencesBacking, loginItem: any LoginItemManaging, notifications: NotificationCenter) {
        self.defaults = defaults
        self.loginItem = loginItem
        self.notifications = notifications
        defaults.register(defaults: [
            Key.launchAtLogin: false,
            Key.showSettingsOnLaunch: true,
            Key.autoCollapse: true,
            Key.autoCollapseDelay: 10.0,
            Key.alwaysHidden: false,
            Key.separatorsHidden: false,
            Key.hoverToExpand: false,
            Key.useFullMenuBar: false,
            Key.focusMinutes: 25,
            Key.shortBreakMinutes: 5,
            Key.longBreakMinutes: 15,
            Key.showTimerWhenIdle: false,
            Key.playCompletionSound: false,
            Key.collapseWhenFocusStarts: true,
            Key.tickerEnabled: false,
            Key.tickerRotationSeconds: 5.0,
            Key.didCompleteOnboarding: false
        ])

        launchAtLogin = defaults.bool(forKey: Key.launchAtLogin)
        showSettingsOnLaunch = defaults.bool(forKey: Key.showSettingsOnLaunch)
        autoCollapse = defaults.bool(forKey: Key.autoCollapse)
        autoCollapseDelay = defaults.double(forKey: Key.autoCollapseDelay)
        alwaysHidden = defaults.bool(forKey: Key.alwaysHidden)
        separatorsHidden = defaults.bool(forKey: Key.separatorsHidden)
        hoverToExpand = defaults.bool(forKey: Key.hoverToExpand)
        useFullMenuBar = defaults.bool(forKey: Key.useFullMenuBar)
        shortcut = Self.decode(KeyboardShortcut.self, key: Key.shortcut, defaults: defaults) ?? .suggested
        focusMinutes = defaults.integer(forKey: Key.focusMinutes)
        shortBreakMinutes = defaults.integer(forKey: Key.shortBreakMinutes)
        longBreakMinutes = defaults.integer(forKey: Key.longBreakMinutes)
        showTimerWhenIdle = defaults.bool(forKey: Key.showTimerWhenIdle)
        playCompletionSound = defaults.bool(forKey: Key.playCompletionSound)
        collapseWhenFocusStarts = defaults.bool(forKey: Key.collapseWhenFocusStarts)
        tickerEnabled = defaults.bool(forKey: Key.tickerEnabled)
        tickerRotationSeconds = defaults.double(forKey: Key.tickerRotationSeconds)
        let decodedQuotes = Self.decode([TickerQuote].self, key: Key.tickerQuotes, defaults: defaults) ?? []
        tickerQuotes = Array(decodedQuotes.prefix(20)).map(\.normalizedForStorage)
        didCompleteOnboarding = defaults.bool(forKey: Key.didCompleteOnboarding)
        isLoading = false
    }

    var loginItemStatusText: String {
        loginItem.statusText
    }

    func resetAllSettings() {
        isLoading = true
        for key in [
            Key.launchAtLogin, Key.showSettingsOnLaunch, Key.autoCollapse,
            Key.autoCollapseDelay, Key.alwaysHidden, Key.separatorsHidden,
            Key.hoverToExpand, Key.useFullMenuBar, Key.shortcut,
            Key.focusMinutes, Key.shortBreakMinutes, Key.longBreakMinutes,
            Key.showTimerWhenIdle, Key.playCompletionSound,
            Key.collapseWhenFocusStarts, Key.tickerEnabled,
            Key.tickerRotationSeconds, Key.tickerQuotes, Key.didCompleteOnboarding
        ] {
            defaults.removeObject(forKey: key)
        }
        launchAtLogin = false
        showSettingsOnLaunch = true
        autoCollapse = true
        autoCollapseDelay = 10
        alwaysHidden = false
        separatorsHidden = false
        hoverToExpand = false
        useFullMenuBar = false
        shortcut = .suggested
        focusMinutes = 25
        shortBreakMinutes = 5
        longBreakMinutes = 15
        showTimerWhenIdle = false
        playCompletionSound = false
        collapseWhenFocusStarts = true
        tickerEnabled = false
        tickerRotationSeconds = 5
        tickerQuotes = []
        didCompleteOnboarding = false
        isLoading = false
        updateLoginItem()
        post(.privateBarPreferencesChanged)
        post(.privateBarShortcutChanged)
        post(.privateBarTickerChanged)
    }

    func setShortcutRegistrationStatus(_ status: String) {
        shortcutRegistrationStatus = status
    }

    private func updateLoginItem() {
        guard !isLoading else { return }
        do {
            try loginItem.setEnabled(launchAtLogin)
        } catch {
            NSLog("PrivateBar login item update failed: \(error.localizedDescription)")
        }
    }

    private func save(_ key: String, _ value: Any) {
        guard !isLoading else { return }
        defaults.set(value, forKey: key)
        post(.privateBarPreferencesChanged)
    }

    private func saveCodable<T: Encodable>(_ key: String, _ value: T?) {
        guard !isLoading else { return }
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
        post(.privateBarPreferencesChanged)
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String, defaults: any PreferencesBacking) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func post(_ name: Notification.Name) {
        guard !isLoading else { return }
        notifications.post(name: name, object: self)
    }

    private func bounded<T: Comparable>(_ value: T, _ range: ClosedRange<T>) -> T {
        min(range.upperBound, max(range.lowerBound, value))
    }
}
