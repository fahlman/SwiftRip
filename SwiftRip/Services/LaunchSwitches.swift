//
//  LaunchSwitches.swift
//  SwiftRip
//

import Foundation

/// Everything tests can change about how SwiftRip starts. Each switch is an environment
/// variable, which screen tests set with `XCUIApplication.launchEnvironment`.
nonisolated struct LaunchSwitches: Equatable, Sendable {
    static var current: LaunchSwitches {
        LaunchSwitches(environment: ProcessInfo.processInfo.environment, isRunningUnderXCTest: isRunningUnderXCTest())
    }

    /// Settings storage to use instead of the user's own.
    let settingsSuiteName: String?
    let hidesUsageNotice: Bool
    let hidesOutputFolderPrompt: Bool
    /// Asks for an output folder even if there is one. It wins over hiding the prompt.
    let forcesOutputFolderPrompt: Bool

    /// Unit tests run inside the app, where a prompt would be in the way. A screen test
    /// can still ask for the notice, by setting its switch to "0".
    init(environment: [String: String], isRunningUnderXCTest: Bool) {
        func isOn(_ name: String, unlessSet defaultValue: Bool = false) -> Bool {
            environment[name].map { $0 == "1" } ?? defaultValue
        }

        settingsSuiteName = environment["SWIFTRIP_APP_SETTINGS_SUITE"]
        hidesUsageNotice = isOn("SWIFTRIP_SUPPRESS_USAGE_NOTICE", unlessSet: isRunningUnderXCTest)
        forcesOutputFolderPrompt = isOn("SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT")
        hidesOutputFolderPrompt = !forcesOutputFolderPrompt
            && (isRunningUnderXCTest || isOn("SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT"))
    }

    static func isRunningUnderXCTest(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments,
        bundlePaths: [String] = Bundle.allBundles.map(\.bundlePath)
    ) -> Bool {
        environment.keys.contains { $0.hasPrefix("XCTest") || $0.hasPrefix("XCInjectBundle") }
            || arguments.contains { $0.hasPrefix("-XCTest") || $0.contains(".xctest") }
            || bundlePaths.contains { $0.hasSuffix(".xctest") || $0.contains("/XCTest.framework") }
    }
}
