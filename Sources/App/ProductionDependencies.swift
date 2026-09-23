import Foundation
import ServiceManagement
import AppKit

// This file belongs only to the application target, never the logic-test graph.
extension UserDefaults: PreferencesBacking {}

extension PreferencesStore {
    static let shared = PreferencesStore(
        defaults: UserDefaults.standard,
        loginItem: SystemLoginItemManager(),
        notifications: .default
    )
}

extension FocusTimerController {
    static let shared = FocusTimerController(
        preferences: .shared, scheduler: RunLoopScheduler(), notifications: .default,
        completionSound: { NSSound.beep() }
    )
}

extension LocalTickerController {
    static let shared = LocalTickerController(
        preferences: .shared, scheduler: RunLoopScheduler(), notifications: .default
    )
}

@MainActor
private final class RunLoopScheduler: RepeatingScheduling {
    func schedule(every interval: TimeInterval, action: @escaping @MainActor () -> Void) -> any ScheduledWork {
        let work = RunLoopWork()
        work.timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak work] _ in
            Task { @MainActor in
                guard let work, work.timer != nil else { return }
                action()
            }
        }
        if let timer = work.timer { RunLoop.main.add(timer, forMode: .common) }
        return work
    }
}

@MainActor
private final class RunLoopWork: ScheduledWork {
    var timer: Timer?
    func cancel() { timer?.invalidate(); timer = nil }
    deinit { timer?.invalidate() }
}

@MainActor
private final class SystemLoginItemManager: LoginItemManaging {
    var statusText: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "Enabled in System Settings"
        case .requiresApproval: return "Needs approval in System Settings"
        case .notFound: return "Unavailable in this build location"
        default: return "Not enabled"
        }
    }

    func setEnabled(_ enabled: Bool) throws {
        if enabled, SMAppService.mainApp.status != .enabled {
            try SMAppService.mainApp.register()
        } else if !enabled, SMAppService.mainApp.status != .notRegistered {
            try SMAppService.mainApp.unregister()
        }
    }
}
