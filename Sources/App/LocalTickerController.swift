import Foundation

@MainActor
final class LocalTickerController {

    private let preferences: PreferencesStore
    private var timer: (any ScheduledWork)?
    private let scheduler: any RepeatingScheduling
    private let notifications: NotificationCenter
    private var observer: NSObjectProtocol?
    private(set) var index = 0

    var isRotationScheduled: Bool { timer != nil }

    init(preferences: PreferencesStore, scheduler: any RepeatingScheduling, notifications: NotificationCenter) {
        self.preferences = preferences
        self.scheduler = scheduler
        self.notifications = notifications
        observer = notifications.addObserver(
            forName: .privateBarTickerChanged,
            object: nil,
            queue: .main
        ) { [weak self, weak preferences] notification in
            guard let changed = notification.object as? PreferencesStore, changed === preferences else { return }
            // PreferencesStore publishes on MainActor and this observer is delivered
            // on the main queue. Apply changes before the preference mutation returns.
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    deinit {
        if let observer { notifications.removeObserver(observer) }
    }

    var currentQuote: TickerQuote? {
        let usable = preferences.tickerQuotes.filter { !$0.menuBarText.isEmpty }
        guard !usable.isEmpty else { return nil }
        return usable[index % usable.count]
    }

    func showNext() {
        let count = preferences.tickerQuotes.filter { !$0.menuBarText.isEmpty }.count
        guard count > 0 else { return }
        index = (index + 1) % count
        notifications.post(name: .privateBarTickerChanged, object: self)
    }

    private func reload() {
        timer?.cancel()
        timer = nil
        let count = preferences.tickerQuotes.filter { !$0.menuBarText.isEmpty }.count
        index = count == 0 ? 0 : min(index, count - 1)
        guard preferences.tickerEnabled, count > 1 else { return }
        timer = scheduler.schedule(every: preferences.tickerRotationSeconds) { [weak self] in self?.showNext() }
    }
}
