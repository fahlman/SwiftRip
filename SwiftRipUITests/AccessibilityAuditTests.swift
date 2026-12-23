//
//  AccessibilityAuditTests.swift
//  SwiftRipUITests
//

import XCTest

/// Xcode's own accessibility check of each screen, in light and dark. It finds
/// problems such as missing labels, low contrast and text that's cut off.
final class AccessibilityAuditTests: XCTestCase {

    override class var runsForEachTargetApplicationUIConfiguration: Bool {
        true
    }

    @MainActor
    func testMainWindow() throws {
        let app = try XCUIApplication.launchSwiftRip()
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 5))

        try app.performAccessibilityAudit()
    }

    @MainActor
    func testSettings() throws {
        let app = try XCUIApplication.launchSwiftRip()
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.element("Output Location:").waitForExistence(timeout: 5))

        try app.performAccessibilityAudit()

        app.staticTexts["Completion"].firstMatch.click()
        XCTAssertTrue(app.element("Sound:").waitForExistence(timeout: 5))

        try app.performAccessibilityAudit()

        app.staticTexts["Updates"].firstMatch.click()
        XCTAssertTrue(app.element("Check for updates automatically").waitForExistence(timeout: 5))

        try app.performAccessibilityAudit()
    }
}
