//
//  XCUIApplication+SwiftRip.swift
//  SwiftRipUITests
//

import XCTest

extension XCUIApplication {
    /// Starts SwiftRip with settings of its own and without its first prompts.
    /// `LaunchSwitches` in the app lists what `environment` can set.
    static func launchSwiftRip(environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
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
