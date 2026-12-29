import Foundation
import Testing
import SwiftRipScriptsCore

/// What keeps the pop-up menu check from using or quitting somebody else's SwiftRip. Every
/// app here is a stand-in, so nothing is opened.
struct OwnCopyTests {
    private static let app = URL(filePath: "/Build/SwiftRip.app")

    /// An installed SwiftRip has the first ID. The last is a Debug copy from another place.
    @Test(arguments: [
        ("fahlsing.com.SwiftRip", "/Build/SwiftRip.app"),
        ("fahlsing.com.SwiftRip", "/Applications/SwiftRip.app"),
        (nil, "/Build/SwiftRip.app"),
        ("fahlsing.com.SwiftRip.debug", "/Elsewhere/SwiftRip.app")
    ] as [(String?, String)])
    func anyOtherAppIsLeftAlone(_ bundleIdentifier: String?, _ path: String) {
        let other = StandInApp(1, bundleIdentifier: bundleIdentifier, path: path)

        #expect(throws: ScriptFailure.self) {
            try OwnCopy(other, openedFrom: Self.app) { [other] }
        }
        #expect(other.requests.isEmpty)
    }

    @Test func aSecondCopyStopsTheCheckAndIsLeftAlone() throws {
        let own = StandInApp(1)
        let other = StandInApp(2)
        var open = [own]
        let copy = try OwnCopy(own, openedFrom: Self.app) { open }
        try copy.checkThatItIsTheOnlyOne()

        // macOS can list them in any order.
        open = [other, own]
        #expect(throws: ScriptFailure.self) { try copy.checkThatItIsTheOnlyOne() }

        #expect(copy.processIdentifier == 1)
        #expect(copy.quit { $0() })
        #expect(own.requests == [.quit])
        #expect(other.requests.isEmpty)
    }

    /// The other copy is the only one left, but it isn't the script's.
    @Test func theCheckStopsIfItsOwnCopyIsGone() throws {
        let own = StandInApp(1)
        let other = StandInApp(2)
        let copy = try OwnCopy(own, openedFrom: Self.app) { [other] }
        own.isTerminated = true

        #expect(throws: ScriptFailure.self) { try copy.checkThatItIsTheOnlyOne() }
        #expect(copy.quit { $0() })
        #expect(own.requests.isEmpty)
        #expect(other.requests.isEmpty)
    }

    @Test func onlyItsOwnCopyIsForcedToQuit() throws {
        let own = StandInApp(1, quitsWhen: .forcedToQuit)
        let other = StandInApp(2)
        let copy = try OwnCopy(own, openedFrom: Self.app) { [own, other] }

        #expect(copy.quit { $0() })
        #expect(own.requests == [.quit, .forcedToQuit])
        #expect(other.requests.isEmpty)
    }

    @Test func aCopyThatStaysOpenIsReported() throws {
        let own = StandInApp(1, quitsWhen: nil)
        let copy = try OwnCopy(own, openedFrom: Self.app) { [own] }

        #expect(!copy.quit { $0() })
        #expect(own.requests == [.quit, .forcedToQuit])
    }
}

private final class StandInApp: RunningCopy {
    enum Request {
        case quit
        case forcedToQuit
    }

    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let bundleURL: URL?
    var isTerminated = false
    private(set) var requests: [Request] = []
    private let lastRequest: Request?

    /// `quitsWhen` is what makes it quit, or nil if nothing does.
    init(
        _ processIdentifier: pid_t,
        bundleIdentifier: String? = debugBundleIdentifier,
        path: String = "/Build/SwiftRip.app",
        quitsWhen lastRequest: Request? = .quit
    ) {
        self.processIdentifier = processIdentifier
        self.bundleIdentifier = bundleIdentifier
        bundleURL = URL(filePath: path)
        self.lastRequest = lastRequest
    }

    func terminate() -> Bool {
        receive(.quit)
    }

    func forceTerminate() -> Bool {
        receive(.forcedToQuit)
    }

    /// Like macOS, it only says that the request was sent.
    private func receive(_ request: Request) -> Bool {
        requests.append(request)
        if request == lastRequest {
            isTerminated = true
        }
        return true
    }
}
