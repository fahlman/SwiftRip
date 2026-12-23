//
//  SwiftRipApp.swift
//  SwiftRip
//

import AppKit
import Sparkle
import SwiftUI

@main
struct SwiftRipApp: App {

    @NSApplicationDelegateAdaptor(SwiftRipAppDelegate.self) private var appDelegate
    /// Runs Sparkle, and says so if it can't start.
    private let updaterController: SPUStandardUpdaterController
    private let updater: AppUpdater

    init() {
        updaterController = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        updater = AppUpdater(updaterController.updater)
    }

    var body: some Scene {
        Window(RipConfiguration.appName, id: "main") {
            ContentView()
        }
        .defaultSize(
            width: SwiftRipLayout.MainWindow.defaultWidth,
            height: SwiftRipLayout.MainWindow.defaultHeight
        )
        .defaultPosition(.center)
        .commands {
            SwiftRipCommands(updater: updater)
        }

        Settings {
            SettingsView(updater: updater)
        }
        .defaultSize(
            width: SwiftRipLayout.SettingsWindow.defaultWidth,
            height: SwiftRipLayout.SettingsWindow.defaultHeight
        )
        .windowResizability(.contentMinSize)
    }
}

@MainActor
final class SwiftRipAppDelegate: NSObject, NSApplicationDelegate {
    var interruptionCoordinator = RipInterruptionCoordinator.shared

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard interruptionCoordinator.shouldConfirmAppQuit else {
            return .terminateNow
        }

        interruptionCoordinator.requestAppQuitConfirmation()
        return .terminateCancel
    }
}
