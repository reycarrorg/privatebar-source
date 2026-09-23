import AppKit
import Carbon
import Foundation

enum AppPresentation: Equatable {
    case setup
    case optionalSettings
    case recoverySetup
    case recoveryGeneral

    static func initial(optionHeld: Bool, onboardingComplete: Bool) -> AppPresentation {
        if optionHeld {
            return onboardingComplete ? .recoveryGeneral : .recoverySetup
        }
        return onboardingComplete ? .optionalSettings : .setup
    }

    static func reopen(onboardingComplete: Bool) -> AppPresentation {
        onboardingComplete ? .recoveryGeneral : .recoverySetup
    }

    var requiresSafeReveal: Bool {
        self == .recoverySetup || self == .recoveryGeneral
    }
}

struct ReopenPresentationGate: Equatable {
    private(set) var isPresenting = false

    mutating func begin() -> Bool {
        guard !isPresenting else { return false }
        isPresenting = true
        return true
    }

    mutating func finish() {
        isPresenting = false
    }
}

struct OpenApplicationEventGate: Equatable {
    private(set) var shouldRecover = false

    mutating func arm() {
        shouldRecover = true
    }

    mutating func disarm() {
        shouldRecover = false
    }
}

final class StrongLifetimeOwner<Instance: AnyObject> {
    private(set) var instance: Instance?

    func retain(_ instance: Instance) {
        self.instance = instance
    }

    func release() {
        instance = nil
    }
}

enum RecoveryAppleEventRoute: CaseIterable, Equatable {
    case openApplication
    case reopenApplication

    var eventID: AEEventID {
        switch self {
        case .openApplication:
            AEEventID(kAEOpenApplication)
        case .reopenApplication:
            AEEventID(kAEReopenApplication)
        }
    }
}

enum StatusItemPlacement: Equatable {
    case safe
    case unsafe
    case unavailable

    static func evaluate(controlX: CGFloat?, separatorX: CGFloat?, rightToLeft: Bool) -> StatusItemPlacement {
        guard let controlX, let separatorX else { return .unavailable }
        let correctlyOrdered = rightToLeft ? controlX <= separatorX : controlX >= separatorX
        return correctlyOrdered ? .safe : .unsafe
    }
}

enum AutomaticCollapsePolicy {
    static func shouldSchedule(
        onboardingComplete: Bool,
        enabled: Bool,
        alreadyCollapsed: Bool,
        compatibilitySuppressed: Bool
    ) -> Bool {
        onboardingComplete && enabled && !alreadyCollapsed && !compatibilitySuppressed
    }
}

enum CollapseGeometry {
    static let expandedLength: CGFloat = 20

    static func collapsedLength(screenWidths: [CGFloat]) -> CGFloat {
        let widest = screenWidths.max() ?? 1_728
        return max(500, min(widest * 2, 10_000))
    }

    static func isPointInMenuBar(_ point: CGPoint, screens: [NSScreen]) -> Bool {
        isPointInMenuBar(
            point,
            screenBounds: screens.map { ScreenBounds(frame: $0.frame, visibleFrame: $0.visibleFrame) }
        )
    }

    static func isPointInMenuBar(_ point: CGPoint, screenBounds: [ScreenBounds]) -> Bool {
        screenBounds.contains { screen in
            let frame = screen.frame
            let visible = screen.visibleFrame
            return point.x >= frame.minX && point.x <= frame.maxX
                && point.y >= visible.maxY && point.y <= frame.maxY
        }
    }
}

struct ScreenBounds: Equatable {
    var frame: CGRect
    var visibleFrame: CGRect
}

struct AutoCollapseGate: Equatable {
    private(set) var snoozeUntil: Date?

    mutating func snooze(for interval: TimeInterval, at date: Date) {
        snoozeUntil = date.addingTimeInterval(max(0, interval))
    }

    mutating func remainingSnooze(at date: Date) -> TimeInterval? {
        guard let snoozeUntil else { return nil }
        let remaining = snoozeUntil.timeIntervalSince(date)
        guard remaining > 0 else {
            self.snoozeUntil = nil
            return nil
        }
        return remaining
    }

    mutating func permitsAutomaticCollapse(at date: Date) -> Bool {
        remainingSnooze(at: date) == nil
    }
}

struct TickerQuote: Identifiable, Codable, Equatable {
    var id: UUID
    var symbol: String
    var value: String
    var change: String
    var note: String

    init(
        id: UUID = UUID(),
        symbol: String = "",
        value: String = "",
        change: String = "",
        note: String = ""
    ) {
        self.id = id
        self.symbol = symbol
        self.value = value
        self.change = change
        self.note = note
    }

    var normalizedSymbol: String {
        String(symbol.uppercased().filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }.prefix(10))
    }

    var menuBarText: String {
        let parts = [normalizedSymbol, clean(value, limit: 16), clean(change, limit: 12)]
            .filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    var accessibleSummary: String {
        let base = menuBarText.isEmpty ? "Empty local ticker card" : menuBarText
        let cleanNote = normalizedNote
        return cleanNote.isEmpty ? base : "\(base), \(cleanNote)"
    }

    var normalizedNote: String {
        clean(note, limit: 80)
    }

    var normalizedForStorage: TickerQuote {
        TickerQuote(
            id: id,
            symbol: clean(symbol, limit: 32),
            value: clean(value, limit: 64),
            change: clean(change, limit: 64),
            note: clean(note, limit: 256)
        )
    }

    private func clean(_ text: String, limit: Int) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(collapsed.prefix(limit))
    }
}

struct KeyboardShortcut: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32
    var displayName: String

    static let suggested = KeyboardShortcut(
        keyCode: 11, // B on ANSI keyboards
        carbonModifiers: UInt32(cmdKey | optionKey),
        displayName: "⌘⌥B"
    )
}

struct FocusClock: Equatable {
    enum Mode: String, Equatable {
        case countdown
        case stopwatch
    }

    enum State: Equatable {
        case idle
        case running
        case paused
        case completed
    }

    private(set) var mode: Mode = .countdown
    private(set) var state: State = .idle
    private(set) var duration: TimeInterval = 0
    private(set) var accumulated: TimeInterval = 0
    private(set) var anchorDate: Date?

    mutating func startCountdown(seconds: TimeInterval, at date: Date) {
        mode = .countdown
        state = .running
        duration = max(1, seconds)
        accumulated = 0
        anchorDate = date
    }

    mutating func startStopwatch(at date: Date) {
        mode = .stopwatch
        state = .running
        duration = 0
        accumulated = 0
        anchorDate = date
    }

    mutating func pause(at date: Date) {
        guard state == .running else { return }
        accumulated = elapsed(at: date)
        anchorDate = nil
        state = .paused
    }

    mutating func resume(at date: Date) {
        guard state == .paused else { return }
        anchorDate = date
        state = .running
    }

    mutating func add(seconds: TimeInterval, at date: Date) {
        guard mode == .countdown, state != .idle else { return }
        if state == .running {
            accumulated = elapsed(at: date)
            anchorDate = date
        }
        duration += max(0, seconds)
        if state == .completed {
            state = .paused
        }
    }

    mutating func update(at date: Date) -> Bool {
        guard mode == .countdown, state == .running, remaining(at: date) <= 0 else { return false }
        accumulated = duration
        anchorDate = nil
        state = .completed
        return true
    }

    mutating func stop() {
        state = .idle
        duration = 0
        accumulated = 0
        anchorDate = nil
    }

    func elapsed(at date: Date) -> TimeInterval {
        let live = anchorDate.map { max(0, date.timeIntervalSince($0)) } ?? 0
        return max(0, accumulated + live)
    }

    func remaining(at date: Date) -> TimeInterval {
        guard mode == .countdown else { return 0 }
        return max(0, duration - elapsed(at: date))
    }

    func progress(at date: Date) -> Double {
        guard mode == .countdown, duration > 0 else { return 0 }
        return min(1, max(0, elapsed(at: date) / duration))
    }

    func displayText(at date: Date) -> String {
        let seconds: Int
        if state == .completed {
            return "Done"
        } else if mode == .countdown {
            seconds = Int(ceil(remaining(at: date)))
        } else {
            seconds = Int(elapsed(at: date))
        }

        if seconds >= 3_600 {
            return String(format: "%d:%02d:%02d", seconds / 3_600, (seconds % 3_600) / 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

enum MenuBarCompatibility: Equatable {
    case checking
    case supported
    case unverifiedNewSystem
    case restricted

    var title: String {
        switch self {
        case .checking: return "Checking menu bar geometry"
        case .supported: return "Separator geometry responded"
        case .unverifiedNewSystem: return "Legacy hiding is unverified on this macOS"
        case .restricted: return "Automatic hiding paused for safety"
        }
    }

    var explanation: String {
        switch self {
        case .checking:
            return "Position the separator and arrow, then test collapse and reveal. Automatic hiding requires completed setup."
        case .supported:
            return "The separator accepted its requested size. Check that your icons actually move and remain reachable; geometry alone does not verify concealment."
        case .unverifiedNewSystem:
            return "This macOS uses a newer menu bar. Separator measurements cannot confirm icon concealment. Recovery, timers and local quotes remain available."
        case .restricted:
            return "PrivateBar could not establish safe placement or separator expansion. Its controls are restored and automatic hiding is paused. Use Reveal Everything Safely, then review Setup."
        }
    }
}
