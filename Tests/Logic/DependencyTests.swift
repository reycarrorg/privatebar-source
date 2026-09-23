import Foundation
import XCTest

private final class MemoryPreferences: PreferencesBacking {
    var values: [String: Any] = [:]
    var registered: [String: Any] = [:]
    func register(defaults: [String: Any]) { registered.merge(defaults) { _, new in new } }
    private func value(_ key: String) -> Any? { values[key] ?? registered[key] }
    func bool(forKey key: String) -> Bool { (value(key) as? NSNumber)?.boolValue ?? false }
    func integer(forKey key: String) -> Int { (value(key) as? NSNumber)?.intValue ?? 0 }
    func double(forKey key: String) -> Double { (value(key) as? NSNumber)?.doubleValue ?? 0 }
    func data(forKey key: String) -> Data? { value(key) as? Data }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values.removeValue(forKey: key) }
}

@MainActor
private final class FakeLoginItem: LoginItemManaging {
    let statusText = "In-memory login item"
    var requests: [Bool] = []
    func setEnabled(_ enabled: Bool) throws { requests.append(enabled) }
}

@MainActor
private final class ManualScheduler: RepeatingScheduling {
    @MainActor
    final class Work: ScheduledWork {
        var action: (@MainActor () -> Void)?
        init(_ action: @escaping @MainActor () -> Void) { self.action = action }
        func cancel() { action = nil }
    }
    var work: [Work] = []
    var activeCount: Int { work.filter { $0.action != nil }.count }
    func schedule(every interval: TimeInterval, action: @escaping @MainActor () -> Void) -> any ScheduledWork {
        let task = Work(action)
        work.append(task)
        return task
    }
    func fire() { for task in work { task.action?() } }
}

@MainActor
final class DependencyTests: XCTestCase {
    private func store(_ backing: MemoryPreferences, login: FakeLoginItem? = nil,
                       center: NotificationCenter = NotificationCenter()) -> PreferencesStore {
        PreferencesStore(defaults: backing, loginItem: login ?? FakeLoginItem(), notifications: center)
    }

    func testDefaultsDoNotWriteOrChangeLoginItem() {
        let backing = MemoryPreferences()
        let login = FakeLoginItem()
        let preferences = store(backing, login: login)
        XCTAssertFalse(preferences.launchAtLogin)
        XCTAssertFalse(preferences.hoverToExpand)
        XCTAssertFalse(preferences.alwaysHidden)
        XCTAssertFalse(preferences.tickerEnabled)
        XCTAssertTrue(preferences.tickerQuotes.isEmpty)
        XCTAssertEqual(preferences.autoCollapseDelay, 10)
        XCTAssertEqual(preferences.loginItemStatusText, login.statusText)
        XCTAssertTrue(backing.values.isEmpty)
        XCTAssertTrue(login.requests.isEmpty)
    }

    func testNumericSettingsPersistNormalizedValues() {
        let backing = MemoryPreferences()
        let preferences = store(backing)
        preferences.autoCollapseDelay = 999
        preferences.focusMinutes = 0
        preferences.tickerRotationSeconds = 1
        XCTAssertEqual(preferences.autoCollapseDelay, 120)
        XCTAssertEqual(preferences.focusMinutes, 1)
        XCTAssertEqual(preferences.tickerRotationSeconds, 2)
        XCTAssertEqual(backing.double(forKey: "autoCollapseDelay"), 120)
        XCTAssertEqual(backing.integer(forKey: "focusMinutes"), 1)
        XCTAssertEqual(backing.double(forKey: "tickerRotationSeconds"), 2)
    }

    func testQuoteEncodingRoundTripAndMalformedData() {
        let backing = MemoryPreferences()
        store(backing).tickerQuotes = [TickerQuote(symbol: "LOCAL", value: "10", note: "manual")]
        XCTAssertNotNil(backing.data(forKey: "tickerQuotes"))
        XCTAssertEqual(store(backing).tickerQuotes.first?.symbol, "LOCAL")
        backing.set(Data("invalid".utf8), forKey: "tickerQuotes")
        XCTAssertTrue(store(backing).tickerQuotes.isEmpty)
    }

    func testQuotesRetainTwentyCardLimit() {
        let backing = MemoryPreferences()
        store(backing).tickerQuotes = (0..<25).map { TickerQuote(symbol: "Q\($0)") }
        XCTAssertEqual(store(backing).tickerQuotes.count, 20)
    }

    func testResetClearsKnownValuesAndPreservesUnrelatedKeys() {
        let backing = MemoryPreferences()
        let login = FakeLoginItem()
        backing.set("keep", forKey: "unrelated")
        let preferences = store(backing, login: login)
        preferences.tickerQuotes = [TickerQuote(symbol: "LOCAL")]
        preferences.hoverToExpand = true
        preferences.launchAtLogin = true
        preferences.resetAllSettings()
        XCTAssertEqual(Set(backing.values.keys), ["unrelated"])
        XCTAssertFalse(preferences.tickerEnabled)
        XCTAssertFalse(preferences.hoverToExpand)
        XCTAssertFalse(preferences.didCompleteOnboarding)
        XCTAssertTrue(preferences.tickerQuotes.isEmpty)
        XCTAssertEqual(login.requests, [true, false])
    }

    func testShortcutNilRetainsExistingReloadSemantics() {
        let backing = MemoryPreferences()
        store(backing).shortcut = nil
        XCTAssertNil(backing.values["shortcut"])
        XCTAssertEqual(store(backing).shortcut, .suggested)
    }

    func testResetStopsQuoteRotation() {
        let center = NotificationCenter()
        let preferences = store(MemoryPreferences(), center: center)
        preferences.tickerQuotes = [TickerQuote(symbol: "ONE"), TickerQuote(symbol: "TWO")]
        preferences.tickerEnabled = true
        let scheduler = ManualScheduler()
        let ticker = LocalTickerController(preferences: preferences, scheduler: scheduler, notifications: center)
        XCTAssertTrue(ticker.isRotationScheduled)
        preferences.resetAllSettings()
        XCTAssertFalse(ticker.isRotationScheduled)
        XCTAssertEqual(scheduler.activeCount, 0)
    }

    func testQuoteAdvanceDoesNotRescheduleItsOwnTimer() {
        let center = NotificationCenter()
        let preferences = store(MemoryPreferences(), center: center)
        preferences.tickerQuotes = [TickerQuote(symbol: "ONE"), TickerQuote(symbol: "TWO")]
        preferences.tickerEnabled = true
        let scheduler = ManualScheduler()
        let ticker = LocalTickerController(preferences: preferences, scheduler: scheduler, notifications: center)
        ticker.showNext()
        XCTAssertEqual(ticker.currentQuote?.symbol, "TWO")
        XCTAssertEqual(scheduler.work.count, 1)
    }

    func testRunningAndPausedSessionsCannotBeReplaced() {
        let scheduler = ManualScheduler()
        let focus = FocusTimerController(preferences: store(MemoryPreferences()), scheduler: scheduler,
                                         notifications: NotificationCenter(), completionSound: {})
        focus.startFocus()
        let original = focus.clock
        focus.startShortBreak()
        focus.startStopwatch()
        XCTAssertEqual(focus.clock, original)
        focus.togglePause()
        let paused = focus.clock
        focus.startLongBreak()
        XCTAssertEqual(focus.clock, paused)
        XCTAssertFalse(focus.canStartSession)
        XCTAssertEqual(scheduler.activeCount, 0)
        focus.stop()
        focus.startStopwatch()
        XCTAssertEqual(focus.clock.mode, .stopwatch)
    }

    func testCompletionStopsSchedulingAndSoundsOnce() {
        let preferences = store(MemoryPreferences())
        preferences.playCompletionSound = true
        let scheduler = ManualScheduler()
        var date = Date(timeIntervalSince1970: 1000)
        var sounds = 0
        let focus = FocusTimerController(preferences: preferences, scheduler: scheduler,
                                         notifications: NotificationCenter(), completionSound: { sounds += 1 }, now: { date })
        focus.startCountdown(minutes: 1)
        date = date.addingTimeInterval(61)
        scheduler.fire()
        scheduler.fire()
        XCTAssertTrue(focus.isCompleted)
        XCTAssertTrue(focus.canStartSession)
        XCTAssertEqual(sounds, 1)
        XCTAssertEqual(scheduler.activeCount, 0)
    }
}
