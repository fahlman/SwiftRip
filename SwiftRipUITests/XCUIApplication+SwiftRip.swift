//
//  XCUIApplication+SwiftRip.swift
//  SwiftRipUITests
//

import XCTest

extension XCUIApplication {
    /// The SwiftRip built with these tests, not launched yet. Every launch starts here.
    ///
    /// It's the very app that was checked. `XCUIApplication()` would be whichever one
    /// Xcode is set to launch, which can be a Release build.
    static func testedSwiftRip() throws -> XCUIApplication {
        let builtApp = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        return XCUIApplication(url: try TestedApp(at: builtApp).url)
    }

    /// Starts SwiftRip with settings of its own and without its first prompts.
    /// `LaunchSwitches` in the app lists what `environment` can set. `arguments` can
    /// replace a saved setting for this launch, by its key.
    static func launchSwiftRip(
        environment: [String: String] = [:],
        arguments: [String] = []
    ) throws -> XCUIApplication {
        let app = try testedSwiftRip()
        app.launchEnvironment = [
            "SWIFTRIP_APP_SETTINGS_SUITE": "SwiftRipUITests.\(UUID().uuidString)",
            "SWIFTRIP_SUPPRESS_USAGE_NOTICE": "1",
            "SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"
        ].merging(environment) { _, newValue in newValue }
        // From its second launch on, Sparkle would ask in a window of its own whether it may
        // look for updates.
        app.launchArguments = ["-SUEnableAutomaticChecks", "NO"] + arguments
        app.launch()
        return app
    }

    /// Shows a page of Settings, and opens Settings first if it's closed. macOS opens it at
    /// the page that was used last, even by another test.
    func showSettings(_ page: String) {
        typeKey(",", modifierFlags: .command)
        // The open page's name is in the window's title too.
        let tab = toolbars.descendants(matching: .any)[page].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5), page)
        tab.click()
    }

    /// The element with this accessibility identifier or label, whatever kind it is.
    func element(_ identifier: String) -> XCUIElement {
        descendants(matching: .any)[identifier]
    }
}
