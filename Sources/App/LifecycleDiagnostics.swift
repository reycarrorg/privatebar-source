import Foundation
import OSLog

@MainActor
enum LifecycleDiagnostics {
    enum Marker {
        case delegateAssigned
        case applicationDidFinishLaunching
        case menuBarControllerCreated
        case reopenSettingsVisible
        case reopenSettingsNotVisible
    }

    static let optInArgument = "--privatebar-lifecycle-check"

    private static let logger = Logger(
        subsystem: "com.local.privatebar",
        category: "lifecycle"
    )

    static func emit(_ marker: Marker) {
        guard ProcessInfo.processInfo.arguments.contains(optInArgument) else { return }

        switch marker {
        case .delegateAssigned:
            logger.notice("PRIVATEBAR_LIFECYCLE bootstrap-delegate-assigned")
        case .applicationDidFinishLaunching:
            logger.notice("PRIVATEBAR_LIFECYCLE application-did-finish")
        case .menuBarControllerCreated:
            logger.notice("PRIVATEBAR_LIFECYCLE menu-bar-controller-created")
        case .reopenSettingsVisible:
            logger.notice("PRIVATEBAR_LIFECYCLE reopen-settings-visible")
        case .reopenSettingsNotVisible:
            logger.error("PRIVATEBAR_LIFECYCLE reopen-settings-not-visible")
        }
    }
}
