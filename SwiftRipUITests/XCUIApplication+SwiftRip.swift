//
//  XCUIApplication+SwiftRip.swift
//  SwiftRipUITests
//

import XCTest

extension XCUIApplication {
    /// The SwiftRip built with these tests, not launched yet. Every test gets it here.
    ///
    /// It's the very app that was checked. `XCUIApplication()` would be whichever one
    /// Xcode is set to launch, which can be a Release build.
    static func testedSwiftRip() throws -> XCUIApplication {
        let builtApp = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        return XCUIApplication(url: try TestedApp(at: builtApp).url)
    }
}
