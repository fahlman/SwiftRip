//
//  LaunchSwitchesTests.swift
//  SwiftRipTests
//

import Testing
@testable import SwiftRip

struct LaunchSwitchesTests {

    @Test func nothingIsChangedForTheUser() {
        let switches = LaunchSwitches(environment: [:], isRunningUnderXCTest: false)

        #expect(switches.settingsSuiteName == nil)
        #expect(!switches.hidesUsageNotice)
        #expect(!switches.hidesOutputFolderPrompt)
        #expect(!switches.forcesOutputFolderPrompt)
    }

    @Test func eachSwitchIsAnEnvironmentVariable() {
        let switches = LaunchSwitches(
            environment: [
                "SWIFTRIP_APP_SETTINGS_SUITE": "Suite",
                "SWIFTRIP_SUPPRESS_USAGE_NOTICE": "1",
                "SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"
            ],
            isRunningUnderXCTest: false
        )

        #expect(switches.settingsSuiteName == "Suite")
        #expect(switches.hidesUsageNotice)
        #expect(switches.hidesOutputFolderPrompt)
    }

    /// Unit tests run inside the app, and a screen test can still ask for either prompt.
    @Test func promptsStayAwayUnderXCTestUnlessAskedFor() {
        let unitTests = LaunchSwitches(environment: [:], isRunningUnderXCTest: true)
        #expect(unitTests.hidesUsageNotice)
        #expect(unitTests.hidesOutputFolderPrompt)

        let promptTest = LaunchSwitches(
            environment: [
                "SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1",
                "SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"
            ],
            isRunningUnderXCTest: true
        )
        #expect(promptTest.forcesOutputFolderPrompt)
        #expect(!promptTest.hidesOutputFolderPrompt)

        let noticeTest = LaunchSwitches(environment: ["SWIFTRIP_SUPPRESS_USAGE_NOTICE": "0"], isRunningUnderXCTest: true)
        #expect(!noticeTest.hidesUsageNotice)
    }

    @Test func detectsXCTestLaunchConfiguration() {
        #expect(LaunchSwitches.isRunningUnderXCTest(
            environment: ["XCTestConfigurationFilePath": "/tmp/session.xctestconfiguration"],
            arguments: ["SwiftRip"],
            bundlePaths: []
        ))
        #expect(LaunchSwitches.isRunningUnderXCTest(
            environment: ["XCInjectBundle": "/tmp/SwiftRipTests.xctest"],
            arguments: ["SwiftRip"],
            bundlePaths: []
        ))
        #expect(LaunchSwitches.isRunningUnderXCTest(
            environment: [:],
            arguments: ["SwiftRip", "-XCTest", "/tmp/SwiftRipTests.xctest"],
            bundlePaths: []
        ))
        #expect(LaunchSwitches.isRunningUnderXCTest(
            environment: [:],
            arguments: ["SwiftRip"],
            bundlePaths: ["/tmp/SwiftRipTests.xctest"]
        ))
        #expect(!LaunchSwitches.isRunningUnderXCTest(
            environment: [:],
            arguments: ["SwiftRip"],
            bundlePaths: []
        ))
    }
}
