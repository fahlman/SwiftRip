import AppKit

/// What a script needs to know about a running app, so that a test can stand in for one.
public protocol RunningCopy {
    var processIdentifier: pid_t { get }
    var bundleIdentifier: String? { get }
    var bundleURL: URL? { get }
    var isTerminated: Bool { get }
    func terminate() -> Bool
    func forceTerminate() -> Bool
}

extension NSRunningApplication: RunningCopy {}

/// The one copy of SwiftRip that a script opened itself.
///
/// The script talks to this process and quits this process. It never goes by the app's name
/// or ID for that, because somebody can open another copy at any time.
public struct OwnCopy<Copy: RunningCopy> {
    private let copy: Copy
    private let openCopies: () -> [Copy]

    public var processIdentifier: pid_t { copy.processIdentifier }

    /// Takes only what macOS opened for this script: a Debug build, from the place it was asked
    /// to open. Anything else is left alone, because it could be an installed SwiftRip.
    ///
    /// `openCopies` lists every Debug copy that's open, this one included.
    public init(_ copy: Copy, openedFrom app: URL, openCopies: @escaping () -> [Copy]) throws {
        guard copy.bundleIdentifier == debugBundleIdentifier, copy.bundleURL.map(Self.place) == Self.place(app) else {
            throw ScriptFailure("""
            ERROR: macOS opened something else, so it was left alone:
            \(copy.bundleURL?.path ?? "an app without a place") (process \(copy.processIdentifier))
            """)
        }
        self.copy = copy
        self.openCopies = openCopies
    }

    /// Fails if this copy has quit, or if another Debug copy is open too. Call it before each
    /// thing the script does in SwiftRip.
    public func checkThatItIsTheOnlyOne() throws {
        guard !copy.isTerminated else {
            throw ScriptFailure("ERROR: The SwiftRip that this opened has quit.")
        }
        let others = openCopies().filter { $0.processIdentifier != copy.processIdentifier && !$0.isTerminated }
        guard others.isEmpty else {
            let processes = others.map { String($0.processIdentifier) }.joined(separator: ", ")
            throw ScriptFailure("ERROR: Another Debug copy of SwiftRip was opened (process \(processes)), so this stopped.")
        }
    }

    /// Quits this copy and no other, by force if it takes too long. `waitUntil` gives up after
    /// a while and says whether the condition came true. Returns whether this copy is gone.
    public func quit(waitUntil: (() -> Bool) -> Bool) -> Bool {
        if copy.isTerminated { return true }
        _ = copy.terminate()
        if waitUntil({ copy.isTerminated }) { return true }
        _ = copy.forceTerminate()
        return waitUntil { copy.isTerminated }
    }

    private static func place(_ app: URL) -> String {
        app.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

/// Only Debug builds have it, as in the screen tests, so that a script never opens or quits
/// an installed SwiftRip.
public let debugBundleIdentifier = "fahlsing.com.SwiftRip.debug"
