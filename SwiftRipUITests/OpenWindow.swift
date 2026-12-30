//
//  OpenWindow.swift
//  SwiftRipUITests
//

import AppKit

/// One window of an app, as macOS numbers it. The number stays the same whatever the window
/// shows, so it tells a new window from an old one that shows something else now.
///
/// The unit tests compile this file too, so they can check it without opening anything.
struct OpenWindow {
    let number: Int
    let frame: CGRect
    /// False for one that's minimized or in another space, for example.
    let isVisible: Bool

    /// Whether the window in this place was surely opened since `earlier`. Only then can a
    /// test close it, because an older one belongs to whoever uses the Mac.
    ///
    /// An older window that got a new tab isn't new. macOS could give the tab a number of its
    /// own and hide the one the window had. So all windows that were visible have to be visible
    /// still, and no other window can be in this place, not even a hidden one.
    static func isNew(at frame: CGRect, among windows: [OpenWindow]?, since earlier: [OpenWindow]?) -> Bool {
        guard let windows, let earlier else { return false }
        let here = windows.filter { $0.frame.integral == frame.integral }
        guard here.count == 1, let window = here.first, window.isVisible else { return false }
        let visibleNumbers = Set(windows.filter(\.isVisible).map(\.number))
        return !earlier.contains { $0.number == window.number }
            && earlier.filter(\.isVisible).allSatisfy { visibleNumbers.contains($0.number) }
    }

    /// All windows of an app, hidden ones too. Nil if macOS doesn't say enough about each of
    /// them, because one that's missing here would look new later.
    static func all(of bundleIdentifier: String) -> [OpenWindow]? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first,
              let list = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]]
        else { return nil }

        var windows: [OpenWindow] = []
        for entry in list where entry["kCGWindowOwnerPID"] as? Int == Int(app.processIdentifier) {
            guard let layer = entry["kCGWindowLayer"] as? Int else { return nil }
            // Others are menus, tips and the desktop.
            guard layer == Int(CGWindowLevelForKey(.normalWindow)) else { continue }
            guard let number = entry["kCGWindowNumber"] as? Int,
                  let bounds = entry["kCGWindowBounds"] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else { return nil }
            let isVisible = entry["kCGWindowIsOnscreen"] as? Bool ?? false
            windows.append(OpenWindow(number: number, frame: frame, isVisible: isVisible))
        }
        return windows
    }
}
