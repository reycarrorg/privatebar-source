import Foundation

@MainActor
protocol ScheduledWork: AnyObject {
    func cancel()
}

@MainActor
protocol RepeatingScheduling: AnyObject {
    func schedule(every interval: TimeInterval, action: @escaping @MainActor () -> Void) -> any ScheduledWork
}
