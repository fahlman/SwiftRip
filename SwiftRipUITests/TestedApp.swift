//
//  TestedApp.swift
//  SwiftRipUITests
//

import Foundation

/// The only app a screen test may launch: a Debug build of SwiftRip.
///
/// Launching closes any running app with the same bundle ID first. Only a Debug build has
/// an ID of its own, so launching any other could close an installed SwiftRip in the
/// middle of a rip.
///
/// The unit tests compile this file too, so they can check it without launching anything.
struct TestedApp {
    private static let debugBundleID = "fahlsing.com.SwiftRip.debug"

    let url: URL

    init(at url: URL) throws {
        let bundleID = Bundle(url: url)?.bundleIdentifier
        guard bundleID == Self.debugBundleID else {
            throw UnsafeToLaunch(app: url, bundleID: bundleID)
        }
        self.url = url
    }
}

struct UnsafeToLaunch: Error, CustomStringConvertible {
    let app: URL
    let bundleID: String?

    var description: String {
        "Not launched: \(app.path) has the bundle ID \(bundleID ?? "(unreadable)"). Screen tests run only on a Debug build, because launching any other could close an installed SwiftRip."
    }
}
