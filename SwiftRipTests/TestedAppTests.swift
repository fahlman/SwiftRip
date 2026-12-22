//
//  TestedAppTests.swift
//  SwiftRipTests
//

import Foundation
import Testing

/// Screen tests can only run where they may close a SwiftRip, so what keeps them from
/// closing the wrong one is checked here, where nothing is launched.
struct TestedAppTests {
    @Test func aDebugBuildMayBeLaunched() throws {
        try withApp(bundleID: "fahlsing.com.SwiftRip.debug") { app in
            let testedApp = try TestedApp(at: app)
            #expect(testedApp.url == app)
        }
    }

    @Test(arguments: ["fahlsing.com.SwiftRip", "fahlsing.com.SwiftRip.debug.other", nil])
    func anyOtherAppIsRefused(_ bundleID: String?) throws {
        try withApp(bundleID: bundleID) { app in
            let refusal = #expect(throws: UnsafeToLaunch.self) { try TestedApp(at: app) }
            #expect(refusal?.bundleID == bundleID)
        }
    }

    @Test func aMissingAppIsRefused() {
        let app = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/SwiftRip.app")

        #expect(throws: UnsafeToLaunch.self) { try TestedApp(at: app) }
    }

    /// The app these tests run in is the one that was built, whichever way.
    @Test func theBuiltAppMayBeLaunchedOnlyIfItIsADebugBuild() {
        #if DEBUG
        #expect(throws: Never.self) { try TestedApp(at: Bundle.main.bundleURL) }
        #else
        #expect(throws: UnsafeToLaunch.self) { try TestedApp(at: Bundle.main.bundleURL) }
        #endif
    }

    /// An app with nothing in it but its name and bundle ID.
    private func withApp(bundleID: String?, _ check: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = folder.appending(path: "SwiftRip.app")
        let contents = app.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)

        var info = ["CFBundleName": "SwiftRip"]
        info["CFBundleIdentifier"] = bundleID
        try PropertyListEncoder().encode(info).write(to: contents.appending(path: "Info.plist"))
        try check(app)
    }
}
