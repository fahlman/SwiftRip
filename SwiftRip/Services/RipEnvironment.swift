//
//  RipEnvironment.swift
//  SwiftRip
//

import Foundation

/// What a rip works with outside the app's own code, so tests can stand in for it.
@MainActor
struct RipEnvironment {
    let configuration: RipConfiguration
    let fileManager: FileManager
    let handBrakeRunner: HandBrakeRunning
    let dvdInputAccessProvider: any SecurityScopedResourceAccessProviding
    let appSettings: AppSettings
    let ripNotifier: RipNotifying
    let dvdDeviceEjector: DVDDeviceEjecting
    let logDirectoryURL: URL
    let dateProvider: @Sendable () -> Date

    static var production: RipEnvironment {
        RipEnvironment(
            configuration: .production,
            fileManager: .default,
            handBrakeRunner: ProcessHandBrakeRunner(),
            dvdInputAccessProvider: DefaultSecurityScopedResourceAccessProvider(),
            appSettings: .shared,
            ripNotifier: SystemRipNotifier(),
            dvdDeviceEjector: WorkspaceDVDDeviceEjector(),
            logDirectoryURL: .libraryDirectory
                .appending(path: "Logs", directoryHint: .isDirectory)
                .appending(path: "SwiftRip", directoryHint: .isDirectory),
            dateProvider: { Date() }
        )
    }
}
