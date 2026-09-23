import Combine
import Foundation

@MainActor
final class FocusTimerController: ObservableObject {

    @Published private(set) var clock = FocusClock()
    @Published private(set) var displayText = "Focus"
    @Published private(set) var progress = 0.0

    private var timer: (any ScheduledWork)?
    private let scheduler: any RepeatingScheduling
    private let notifications: NotificationCenter
    private let completionSound: () -> Void
    private let now: () -> Date
    private let preferences: PreferencesStore

    init(preferences: PreferencesStore, scheduler: any RepeatingScheduling,
         notifications: NotificationCenter, completionSound: @escaping () -> Void,
         now: @escaping () -> Date = Date.init) {
        self.preferences = preferences
        self.scheduler = scheduler
        self.notifications = notifications
        self.completionSound = completionSound
        self.now = now
        refresh()
    }

    var isIdle: Bool { clock.state == .idle }
    var isRunning: Bool { clock.state == .running }
    var isPaused: Bool { clock.state == .paused }
    var isCompleted: Bool { clock.state == .completed }
    var canStartSession: Bool { isIdle || isCompleted }
    var stateDescription: String {
        if isIdle { return "Ready" }
        if isCompleted { return "Countdown complete" }
        return "\(clock.mode == .stopwatch ? "Stopwatch" : "Countdown") \(isPaused ? "paused" : "running")"
    }

    func startFocus() {
        startCountdown(minutes: preferences.focusMinutes)
    }

    func startShortBreak() {
        startCountdown(minutes: preferences.shortBreakMinutes)
    }

    func startLongBreak() {
        startCountdown(minutes: preferences.longBreakMinutes)
    }

    func startCountdown(minutes: Int) {
        guard canStartSession else { return }
        clock.startCountdown(seconds: TimeInterval(max(1, minutes) * 60), at: now())
        startTicker()
        refresh()
    }

    func startStopwatch() {
        guard canStartSession else { return }
        clock.startStopwatch(at: now())
        startTicker()
        refresh()
    }

    func togglePause() {
        if clock.state == .running {
            clock.pause(at: now())
            stopTicker()
        } else if clock.state == .paused {
            clock.resume(at: now())
            startTicker()
        }
        refresh()
    }

    func addFiveMinutes() {
        clock.add(seconds: 5 * 60, at: now())
        refresh()
    }

    func stop() {
        clock.stop()
        stopTicker()
        refresh()
    }

    private func startTicker() {
        stopTicker()
        timer = scheduler.schedule(every: 1) { [weak self] in self?.tick() }
    }

    private func stopTicker() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let finished = clock.update(at: now())
        if finished {
            stopTicker()
            if preferences.playCompletionSound {
                completionSound()
            }
        }
        refresh()
    }

    private func refresh() {
        displayText = clock.state == .idle ? "Focus" : clock.displayText(at: now())
        progress = clock.progress(at: now())
        notifications.post(name: .privateBarFocusChanged, object: self)
    }
}
