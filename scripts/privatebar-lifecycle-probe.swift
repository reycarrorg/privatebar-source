import AppKit
import CoreGraphics
import Darwin
import Foundation

enum ProbeError: Error, CustomStringConvertible {
    case usage
    case processNotFound
    case unexpectedProcessCount(Int)
    case executableMismatch(expected: String, actual: String)
    case bundleMismatch(expected: String, actual: String)
    case identifierMismatch(String?)
    case processIdentifierMismatch(expected: pid_t, actual: pid_t)
    case launchServicesOpenFailed(String)
    case launchServicesOpenTimedOut

    var description: String {
        switch self {
        case .usage:
            return "invalid lifecycle probe arguments"
        case .processNotFound:
            return "candidate process was not found"
        case let .unexpectedProcessCount(count):
            return "unexpected PrivateBar process count: \(count)"
        case let .executableMismatch(expected, actual):
            return "candidate executable mismatch: expected \(expected), got \(actual)"
        case let .bundleMismatch(expected, actual):
            return "candidate bundle mismatch: expected \(expected), got \(actual)"
        case let .identifierMismatch(identifier):
            return "candidate bundle identifier mismatch: \(identifier ?? "nil")"
        case let .processIdentifierMismatch(expected, actual):
            return "candidate PID mismatch: expected \(expected), got \(actual)"
        case let .launchServicesOpenFailed(message):
            return "Launch Services open failed: \(message)"
        case .launchServicesOpenTimedOut:
            return "Launch Services open timed out"
        }
    }
}

func canonicalPath(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
}

func executablePath(for pid: pid_t) throws -> String {
    var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
    let length = buffer.withUnsafeMutableBytes { bytes in
        proc_pidpath(pid, bytes.baseAddress, UInt32(bytes.count))
    }
    guard length > 0 else { throw ProbeError.processNotFound }
    return canonicalPath(String(cString: buffer))
}

func privateBarApplications() -> [NSRunningApplication] {
    NSRunningApplication
        .runningApplications(withBundleIdentifier: "com.local.privatebar")
        .filter { !$0.isTerminated }
}

func validatedApplication(
    pid: pid_t,
    expectedExecutable: String,
    expectedBundle: String
) throws -> NSRunningApplication {
    let actualExecutable = try executablePath(for: pid)
    let canonicalExecutable = canonicalPath(expectedExecutable)
    guard actualExecutable == canonicalExecutable else {
        throw ProbeError.executableMismatch(
            expected: canonicalExecutable,
            actual: actualExecutable
        )
    }

    guard let application = NSRunningApplication(processIdentifier: pid) else {
        throw ProbeError.processNotFound
    }
    let actualBundle = application.bundleURL.map { canonicalPath($0.path) } ?? "nil"
    let canonicalBundle = canonicalPath(expectedBundle)
    guard actualBundle == canonicalBundle else {
        throw ProbeError.bundleMismatch(expected: canonicalBundle, actual: actualBundle)
    }
    guard application.bundleIdentifier == "com.local.privatebar" else {
        throw ProbeError.identifierMismatch(application.bundleIdentifier)
    }
    return application
}

func exactApplications(
    expectedExecutable: String,
    expectedBundle: String
) -> [NSRunningApplication] {
    privateBarApplications().filter { application in
        let pid = application.processIdentifier
        guard let bundleURL = application.bundleURL,
              canonicalPath(bundleURL.path) == canonicalPath(expectedBundle),
              (try? executablePath(for: pid)) == canonicalPath(expectedExecutable)
        else { return false }
        return true
    }
}

func assertNoPrivateBarApplication() throws {
    let applications = privateBarApplications()
    guard applications.isEmpty else {
        throw ProbeError.unexpectedProcessCount(applications.count)
    }
}

func assertSoleApplication(
    pid: pid_t,
    expectedExecutable: String,
    expectedBundle: String
) throws {
    let applications = privateBarApplications()
    guard applications.count == 1, let application = applications.first else {
        throw ProbeError.unexpectedProcessCount(applications.count)
    }
    guard application.processIdentifier == pid else {
        throw ProbeError.processIdentifierMismatch(
            expected: pid,
            actual: application.processIdentifier
        )
    }
    _ = try validatedApplication(
        pid: pid,
        expectedExecutable: expectedExecutable,
        expectedBundle: expectedBundle
    )
}

func visibleWindowCount(
    pid: pid_t,
    expectedExecutable: String,
    expectedBundle: String
) throws -> Int {
    _ = try validatedApplication(
        pid: pid,
        expectedExecutable: expectedExecutable,
        expectedBundle: expectedBundle
    )

    guard let rawWindows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        CGWindowID(kCGNullWindowID)
    ) as? [[String: Any]] else { return 0 }

    return rawWindows.filter { window in
        guard let ownerPID = window[kCGWindowOwnerPID as String] as? Int,
              ownerPID == Int(pid),
              let layer = window[kCGWindowLayer as String] as? Int,
              layer == 0,
              let isOnscreen = window[kCGWindowIsOnscreen as String] as? Bool,
              isOnscreen,
              let alpha = window[kCGWindowAlpha as String] as? Double,
              alpha > 0,
              let bounds = window[kCGWindowBounds as String] as? [String: Any],
              let width = bounds["Width"] as? Double,
              let height = bounds["Height"] as? Double
        else { return false }
        return width >= 700 && height >= 540
    }.count
}

func openWithLaunchServices(
    _ bundlePath: String,
    createsNewInstance: Bool,
    activates: Bool,
    arguments: [String]
) throws -> pid_t {
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = activates
    configuration.addsToRecentItems = false
    configuration.promptsUserIfNeeded = false
    configuration.createsNewApplicationInstance = createsNewInstance
    configuration.allowsRunningApplicationSubstitution = false
    configuration.arguments = arguments

    var result: Result<pid_t, Error>?
    NSWorkspace.shared.openApplication(
        at: URL(fileURLWithPath: bundlePath),
        configuration: configuration
    ) { application, error in
        if let error {
            result = .failure(error)
        } else if let application {
            result = .success(application.processIdentifier)
        } else {
            result = .failure(ProbeError.processNotFound)
        }
    }

    let deadline = Date().addingTimeInterval(15)
    while result == nil, Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    guard let result else { throw ProbeError.launchServicesOpenTimedOut }
    do {
        return try result.get()
    } catch {
        throw ProbeError.launchServicesOpenFailed(error.localizedDescription)
    }
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard let command = arguments.first else { throw ProbeError.usage }

    switch command {
    case "assert-none":
        guard arguments.count == 1 else { throw ProbeError.usage }
        try assertNoPrivateBarApplication()
        print("none")
    case "exact-pids":
        guard arguments.count == 3 else { throw ProbeError.usage }
        for application in exactApplications(
            expectedExecutable: arguments[1],
            expectedBundle: arguments[2]
        ) {
            print(application.processIdentifier)
        }
    case "identity":
        guard arguments.count == 4, let pid = pid_t(arguments[1]) else {
            throw ProbeError.usage
        }
        _ = try validatedApplication(
            pid: pid,
            expectedExecutable: arguments[2],
            expectedBundle: arguments[3]
        )
        print("identity-ok")
    case "assert-sole":
        guard arguments.count == 4, let pid = pid_t(arguments[1]) else {
            throw ProbeError.usage
        }
        try assertSoleApplication(
            pid: pid,
            expectedExecutable: arguments[2],
            expectedBundle: arguments[3]
        )
        print("sole-ok")
    case "windows":
        guard arguments.count == 4, let pid = pid_t(arguments[1]) else {
            throw ProbeError.usage
        }
        print(try visibleWindowCount(
            pid: pid,
            expectedExecutable: arguments[2],
            expectedBundle: arguments[3]
        ))
    case "launch":
        guard arguments.count >= 2 else { throw ProbeError.usage }
        print(try openWithLaunchServices(
            arguments[1],
            createsNewInstance: true,
            activates: false,
            arguments: Array(arguments.dropFirst(2))
        ))
    case "open":
        guard arguments.count == 2 else { throw ProbeError.usage }
        print(try openWithLaunchServices(
            arguments[1],
            createsNewInstance: false,
            activates: true,
            arguments: []
        ))
    case "terminate":
        guard arguments.count == 4, let pid = pid_t(arguments[1]) else {
            throw ProbeError.usage
        }
        let application = try validatedApplication(
            pid: pid,
            expectedExecutable: arguments[2],
            expectedBundle: arguments[3]
        )
        guard application.terminate() else {
            throw ProbeError.launchServicesOpenFailed("candidate refused termination")
        }
        print("termination-requested")
    default:
        throw ProbeError.usage
    }
} catch {
    fputs("PrivateBar lifecycle probe failed: \(error)\n", stderr)
    exit(1)
}
