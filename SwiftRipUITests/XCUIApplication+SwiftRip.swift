//
//  XCUIApplication+SwiftRip.swift
//  SwiftRipUITests
//

import XCTest

extension XCUIApplication {
    /// The SwiftRip built with these tests, not launched yet. Every test gets it here.
    ///
    /// `launch()` first closes any running app with the same bundle ID. Only a Debug build
    /// has an ID of its own, so this refuses any other: it could close an installed
    /// SwiftRip in the middle of a rip.
    static func testedSwiftRip() throws -> XCUIApplication {
        let testedApp = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        let bundleID = Bundle(url: testedApp)?.bundleIdentifier
        guard bundleID == "fahlsing.com.SwiftRip.debug" else {
            throw UnsafeToLaunch(app: testedApp, bundleID: bundleID)
        }
        return XCUIApplication()
    }
}

private struct UnsafeToLaunch: Error, CustomStringConvertible {
    let app: URL
    let bundleID: String?

    var description: String {
        "Not launched: \(app.path) has the bundle ID \(bundleID ?? "(unreadable)"). Screen tests run only on a Debug build, because launching any other could close an installed SwiftRip."
    }
}
