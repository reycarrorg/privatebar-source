import AppKit

@main
@MainActor
enum PrivateBarApplication {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        let previousDelegate = application.delegate

        assignDelegate(delegate, to: application)
        precondition(
            application.delegate === delegate,
            "PrivateBar bootstrap could not assign its application delegate"
        )
        LifecycleDiagnostics.emit(.delegateAssigned)

        defer {
            restoreDelegate(
                previousDelegate,
                replacing: delegate,
                on: application
            )
        }

        withExtendedLifetime(delegate) {
            application.run()
        }
    }

    static func assignDelegate(
        _ delegate: any NSApplicationDelegate,
        to application: NSApplication
    ) {
        application.delegate = delegate
    }

    static func restoreDelegate(
        _ previousDelegate: (any NSApplicationDelegate)?,
        replacing installedDelegate: any NSApplicationDelegate,
        on application: NSApplication
    ) {
        guard application.delegate === installedDelegate else { return }
        application.delegate = previousDelegate
    }
}
