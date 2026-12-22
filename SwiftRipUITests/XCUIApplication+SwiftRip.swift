//
//  XCUIApplication+SwiftRip.swift
//  SwiftRipUITests
//

import XCTest

extension XCUIApplication {
    /// The SwiftRip built with these tests, not launched yet. Every launch starts here.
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

    /// Starts SwiftRip with settings of its own and without its first prompts.
    /// `LaunchSwitches` in the app lists what `environment` can set.
    static func launchSwiftRip(environment: [String: String] = [:]) throws -> XCUIApplication {
        let app = try testedSwiftRip()
        app.launchEnvironment = [
            "SWIFTRIP_APP_SETTINGS_SUITE": "SwiftRipUITests.\(UUID().uuidString)",
            "SWIFTRIP_SUPPRESS_USAGE_NOTICE": "1",
            "SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"
        ].merging(environment) { _, newValue in newValue }
        app.launch()
        return app
    }

    /// The element with this accessibility identifier.
    func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier]
    }
}

private struct UnsafeToLaunch: Error, CustomStringConvertible {
    let app: URL
    let bundleID: String?

    var description: String {
        "Not launched: \(app.path) has the bundle ID \(bundleID ?? "(unreadable)"). Screen tests run only on a Debug build, because launching any other could close an installed SwiftRip."
    }
}
