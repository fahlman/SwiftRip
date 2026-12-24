//
//  AccessibilityAuditTests.swift
//  SwiftRipUITests
//

import XCTest

/// Xcode's own accessibility check of each screen. It finds problems such as controls
/// without a label, a role or an action.
///
/// It leaves out contrast. SwiftRip has only macOS's own colors, which `ColorUsageTests`
/// makes sure of, and the check fails even macOS's own window title and sidebar. Without
/// it, nothing here depends on light or dark, or on the language, so one run is enough.
final class AccessibilityAuditTests: XCTestCase {
    @MainActor
    func testMainWindow() throws {
        let app = try XCUIApplication.launchSwiftRip()
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 5))

        try audit(app)
    }

    @MainActor
    func testSettings() throws {
        let app = try XCUIApplication.launchSwiftRip()
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.element("outputDirectoryPathControl").waitForExistence(timeout: 5))

        try audit(app)

        app.staticTexts["Completion"].firstMatch.click()
        XCTAssertTrue(app.element("completionSoundPicker").waitForExistence(timeout: 5))

        try audit(app)

        app.staticTexts["Updates"].firstMatch.click()
        XCTAssertTrue(app.element("automaticUpdateChecksToggle").waitForExistence(timeout: 5))

        try audit(app)
    }

    @MainActor
    private func audit(_ app: XCUIApplication) throws {
        try app.performAccessibilityAudit(for: .all.subtracting(.contrast)) { issue in
            guard let element = issue.element else { return false }

            switch issue.auditType {
            case .sufficientElementDescription:
                // The containers macOS makes for a window and its columns.
                return element.elementType == .group && element.identifier.isEmpty
            case .action:
                // SwiftUI's pop-up buttons, which open without the action it looks for.
                return ["filenameFormatPicker", "completionSoundPicker"].contains(element.identifier)
            default:
                return false
            }
        }
    }
}
