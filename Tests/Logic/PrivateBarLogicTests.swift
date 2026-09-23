import AppKit
import XCTest

final class AppPresentationTests: XCTestCase {
    func testCompletedStartupFollowsPreferencesInsteadOfForcingCollapse() {
        XCTAssertEqual(
            AppPresentation.initial(optionHeld: false, onboardingComplete: true),
            .optionalSettings
        )
    }

    func testOptionStartupAndReopenAlwaysProvideRecovery() {
        XCTAssertEqual(
            AppPresentation.initial(optionHeld: true, onboardingComplete: true),
            .recoveryGeneral
        )
        XCTAssertEqual(AppPresentation.reopen(onboardingComplete: false), .recoverySetup)
        XCTAssertEqual(AppPresentation.reopen(onboardingComplete: true), .recoveryGeneral)
    }

    func testReopenPresentationGateCoalescesDuplicateDelivery() {
        var gate = ReopenPresentationGate()
        XCTAssertTrue(gate.begin())
        XCTAssertFalse(gate.begin())
        XCTAssertTrue(gate.isPresenting)

        gate.finish()
        XCTAssertFalse(gate.isPresenting)
        XCTAssertTrue(gate.begin())
    }

    func testInitialOpenApplicationEventIsIgnoredUntilRecoveryArms() {
        var gate = OpenApplicationEventGate()
        XCTAssertFalse(gate.shouldRecover)
        gate.arm()
        XCTAssertTrue(gate.shouldRecover)
    }

    func testDuplicateOpenAndReopenRecoveryCoalesces() {
        var eventGate = OpenApplicationEventGate()
        var presentationGate = ReopenPresentationGate()
        eventGate.arm()

        XCTAssertTrue(eventGate.shouldRecover)
        XCTAssertTrue(presentationGate.begin())
        XCTAssertFalse(presentationGate.begin())
    }

    func testRecoveryAppleEventTeardownCoversEveryRegisteredRoute() {
        let eventIDs = RecoveryAppleEventRoute.allCases.map(\.eventID)
        XCTAssertEqual(Set(eventIDs), Set([
            AEEventID(kAEOpenApplication),
            AEEventID(kAEReopenApplication)
        ]))

        var gate = OpenApplicationEventGate()
        gate.arm()
        gate.disarm()
        XCTAssertFalse(gate.shouldRecover)
    }

    func testStrongLifetimeOwnerRetainsUntilTeardown() {
        final class Probe {}

        let owner = StrongLifetimeOwner<Probe>()
        weak var weakProbe: Probe?
        autoreleasepool {
            let probe = Probe()
            weakProbe = probe
            owner.retain(probe)
        }

        XCTAssertNotNil(weakProbe)
        XCTAssertTrue(owner.instance === weakProbe)
        owner.release()
        XCTAssertNil(weakProbe)
        XCTAssertNil(owner.instance)
    }
}

final class StatusItemPlacementTests: XCTestCase {
    func testMissingGeometryFailsClosed() {
        XCTAssertEqual(
            StatusItemPlacement.evaluate(controlX: nil, separatorX: 100, rightToLeft: false),
            .unavailable
        )
        XCTAssertEqual(
            StatusItemPlacement.evaluate(controlX: 200, separatorX: nil, rightToLeft: false),
            .unavailable
        )
    }

    func testPlacementSupportsLeftToRightAndRightToLeft() {
        XCTAssertEqual(
            StatusItemPlacement.evaluate(controlX: 200, separatorX: 100, rightToLeft: false),
            .safe
        )
        XCTAssertEqual(
            StatusItemPlacement.evaluate(controlX: 100, separatorX: 200, rightToLeft: false),
            .unsafe
        )
        XCTAssertEqual(
            StatusItemPlacement.evaluate(controlX: 100, separatorX: 200, rightToLeft: true),
            .safe
        )
    }
}

final class AutomaticCollapsePolicyTests: XCTestCase {
    func testDisabledOrCompatibilitySuppressedPolicyNeverSchedules() {
        XCTAssertFalse(AutomaticCollapsePolicy.shouldSchedule(
            onboardingComplete: true,
            enabled: false,
            alreadyCollapsed: false,
            compatibilitySuppressed: false
        ))
        XCTAssertFalse(AutomaticCollapsePolicy.shouldSchedule(
            onboardingComplete: true,
            enabled: true,
            alreadyCollapsed: false,
            compatibilitySuppressed: true
        ))
    }

    func testCompletedEnabledExpandedPolicySchedules() {
        XCTAssertTrue(AutomaticCollapsePolicy.shouldSchedule(
            onboardingComplete: true,
            enabled: true,
            alreadyCollapsed: false,
            compatibilitySuppressed: false
        ))
    }
}

final class CollapseGeometryTests: XCTestCase {
    func testCollapsedLengthUsesWidestScreenAndBounds() {
        XCTAssertEqual(CollapseGeometry.collapsedLength(screenWidths: []), 3_456)
        XCTAssertEqual(CollapseGeometry.collapsedLength(screenWidths: [100, 200]), 500)
        XCTAssertEqual(CollapseGeometry.collapsedLength(screenWidths: [1_440, 3_440]), 6_880)
        XCTAssertEqual(CollapseGeometry.collapsedLength(screenWidths: [8_000]), 10_000)
    }

    func testMenuBarHitTestingSupportsNegativeAndOffsetDisplays() {
        let screens = [
            ScreenBounds(
                frame: CGRect(x: -1_920, y: 200, width: 1_920, height: 1_080),
                visibleFrame: CGRect(x: -1_920, y: 200, width: 1_920, height: 1_055)
            ),
            ScreenBounds(
                frame: CGRect(x: 0, y: 0, width: 1_440, height: 900),
                visibleFrame: CGRect(x: 0, y: 0, width: 1_440, height: 875)
            )
        ]
        XCTAssertTrue(CollapseGeometry.isPointInMenuBar(CGPoint(x: -900, y: 1_270), screenBounds: screens))
        XCTAssertTrue(CollapseGeometry.isPointInMenuBar(CGPoint(x: 700, y: 890), screenBounds: screens))
        XCTAssertFalse(CollapseGeometry.isPointInMenuBar(CGPoint(x: 700, y: 700), screenBounds: screens))
        XCTAssertFalse(CollapseGeometry.isPointInMenuBar(CGPoint(x: -2_000, y: 1_270), screenBounds: screens))
    }
}

final class AutoCollapseGateTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 5_000)

    func testSnoozeBlocksAutomaticCollapseAndExpires() throws {
        var gate = AutoCollapseGate()
        XCTAssertTrue(gate.permitsAutomaticCollapse(at: start))

        gate.snooze(for: 300, at: start)
        XCTAssertFalse(gate.permitsAutomaticCollapse(at: start.addingTimeInterval(299)))
        let remaining = try XCTUnwrap(gate.remainingSnooze(at: start.addingTimeInterval(299)))
        XCTAssertEqual(remaining, 1, accuracy: 0.001)
        XCTAssertTrue(gate.permitsAutomaticCollapse(at: start.addingTimeInterval(300)))
        XCTAssertNil(gate.snoozeUntil)
    }

    func testNewSnoozeReplacesEarlierDeadline() throws {
        var gate = AutoCollapseGate()
        gate.snooze(for: 300, at: start)
        gate.snooze(for: 300, at: start.addingTimeInterval(120))
        let remaining = try XCTUnwrap(gate.remainingSnooze(at: start.addingTimeInterval(300)))
        XCTAssertEqual(remaining, 120, accuracy: 0.001)
    }
}

final class FocusClockTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testCountdownPauseResumeAndCompletion() {
        var clock = FocusClock()
        clock.startCountdown(seconds: 600, at: start)
        XCTAssertEqual(clock.remaining(at: start.addingTimeInterval(125)), 475, accuracy: 0.001)
        XCTAssertEqual(clock.displayText(at: start.addingTimeInterval(125)), "07:55")

        clock.pause(at: start.addingTimeInterval(125))
        XCTAssertEqual(clock.remaining(at: start.addingTimeInterval(500)), 475, accuracy: 0.001)
        clock.resume(at: start.addingTimeInterval(500))
        XCTAssertEqual(clock.remaining(at: start.addingTimeInterval(600)), 375, accuracy: 0.001)

        XCTAssertTrue(clock.update(at: start.addingTimeInterval(1_000)))
        XCTAssertEqual(clock.state, .completed)
        XCTAssertEqual(clock.displayText(at: start.addingTimeInterval(1_000)), "Done")
    }

    func testAddTimeAndProgressClamp() {
        var clock = FocusClock()
        clock.startCountdown(seconds: 60, at: start)
        clock.add(seconds: 300, at: start.addingTimeInterval(30))
        XCTAssertEqual(clock.remaining(at: start.addingTimeInterval(30)), 330, accuracy: 0.001)
        XCTAssertEqual(clock.progress(at: start.addingTimeInterval(30)), 30.0 / 360.0, accuracy: 0.001)
        XCTAssertEqual(clock.progress(at: start.addingTimeInterval(10_000)), 1)
    }

    func testStopwatchAndClockRollbackAreSafe() {
        var clock = FocusClock()
        clock.startStopwatch(at: start)
        XCTAssertEqual(clock.displayText(at: start.addingTimeInterval(65)), "01:05")
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(-20)), 0)
        clock.pause(at: start.addingTimeInterval(3_665))
        XCTAssertEqual(clock.displayText(at: start.addingTimeInterval(9_000)), "1:01:05")
    }

    func testStopReturnsToIdle() {
        var clock = FocusClock()
        clock.startCountdown(seconds: 60, at: start)
        clock.stop()
        XCTAssertEqual(clock.state, .idle)
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(100)), 0)
    }
}

final class TickerQuoteTests: XCTestCase {
    func testNormalizationAndBounds() {
        let quote = TickerQuote(
            symbol: " aapl💥-class.a-too-long ",
            value: "230.15\nsecret second line",
            change: "+1.234567890123456",
            note: "Updated locally"
        )
        XCTAssertEqual(quote.normalizedSymbol, "AAPL-CLASS")
        XCTAssertFalse(quote.menuBarText.contains("\n"))
        XCTAssertLessThanOrEqual(quote.menuBarText.count, 10 + 1 + 16 + 1 + 12)
        XCTAssertTrue(quote.accessibleSummary.contains("Updated locally"))
    }

    func testEmptyQuoteIsExplicit() {
        XCTAssertEqual(TickerQuote().menuBarText, "")
        XCTAssertEqual(TickerQuote().accessibleSummary, "Empty local ticker card")
    }

    func testStorageNormalizationBoundsAndFlattensFields() {
        let quote = TickerQuote(
            symbol: String(repeating: "A", count: 100),
            value: "123\n" + String(repeating: "9", count: 100),
            change: String(repeating: "+", count: 100),
            note: "line one\rline two" + String(repeating: "x", count: 300)
        ).normalizedForStorage
        XCTAssertEqual(quote.symbol.count, 32)
        XCTAssertLessThanOrEqual(quote.value.count, 64)
        XCTAssertLessThanOrEqual(quote.change.count, 64)
        XCTAssertLessThanOrEqual(quote.note.count, 256)
        XCTAssertFalse(quote.value.contains("\n"))
        XCTAssertFalse(quote.note.contains("\r"))
    }
}
