import Foundation

/// The Sparkle feeds published on GitHub Pages.
public enum AppcastFeeds {
    /// `appcast-arm64.xml` serves released builds whose SUFeedURL still names the
    /// architecture-specific feed; new builds use `appcast.xml`.
    public static let fileNames = ["appcast.xml", "appcast-arm64.xml"]

    /// Replaces every feed in the `gh-pages` checkout with this appcast.
    public static func install(_ appcast: URL, in pages: URL) throws {
        for name in fileNames {
            let destination = pages.appending(path: name)
            try removeFileIfPresent(destination)
            try FileManager.default.copyItem(at: appcast, to: destination)
        }
    }
}
