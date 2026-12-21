import Foundation

/// Paths inside the SwiftRip checkout the scripts work on.
public struct Repository: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    /// The checkout this package was built from: `Scripts/` is the package
    /// root, so the repository is its parent. `SWIFTRIP_ROOT` overrides it.
    public static func current(filePath: String = #filePath) -> Repository {
        if let override = environmentValue("SWIFTRIP_ROOT") {
            return Repository(root: URL(fileURLWithPath: override))
        }
        // …/Scripts/Sources/SwiftRipScriptsCore/Repository.swift
        let root = URL(fileURLWithPath: filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return Repository(root: root)
    }

    public func path(_ relativePath: String) -> URL {
        root.appending(path: relativePath)
    }

    public var projectFile: URL { path("SwiftRip.xcodeproj/project.pbxproj") }
    public var project: URL { path("SwiftRip.xcodeproj") }
    public var packageResolved: URL { path("SwiftRip.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved") }
    public var toolsManifest: URL { path("SwiftRip-Tools/Manifest/swiftrip-tools.json") }
    public var fetchToolsScript: URL { path("SwiftRip-Tools/Scripts/fetch-swiftrip-tools.zsh") }
    public var thirdPartyNotices: URL { path("THIRD_PARTY_NOTICES.md") }
    public var sourceOffer: URL { path("SOURCE_OFFER.md") }
    public var sparkleLicense: URL { path("SwiftRip/Resources/Licenses/Sparkle_LICENSE") }
    public var releaseNotesDirectory: URL { path("ReleaseNotes") }
    public var appEntitlements: URL { path("SwiftRip/SwiftRip.entitlements") }

    /// Runs git in this checkout.
    public func git(_ arguments: [String], environment: [String: String] = [:]) throws {
        try Tool.run("git", arguments, environment: environment, in: root)
    }

    public func gitOutput(_ arguments: [String]) throws -> String {
        try Tool.output("git", arguments, in: root)
    }
}

public extension URL {
    func readText() throws -> String {
        do {
            return try String(contentsOf: self, encoding: .utf8)
        } catch {
            throw ScriptFailure("ERROR: Could not read \(path): \(error.localizedDescription)")
        }
    }

    func writeText(_ text: String) throws {
        do {
            try text.write(to: self, atomically: true, encoding: .utf8)
        } catch {
            throw ScriptFailure("ERROR: Could not write \(path): \(error.localizedDescription)")
        }
    }

    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    var isDirectory: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

/// Creates an empty work directory, replacing what an earlier run left there.
/// Refuses unsafe places, and fails if the old contents can't be removed, so a
/// release never picks up stale files.
public func createEmptyWorkDirectory(_ url: URL, label: String, outsideOf protectedRoot: URL) throws {
    try refuseUnsafePath(url, label: label, insideOf: protectedRoot)
    try removeIfPresent(url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
}

/// Removes a file or folder, failing only if it's there and can't be removed.
public func removeIfPresent(_ url: URL) throws {
    do {
        try FileManager.default.removeItem(at: url)
    } catch CocoaError.fileNoSuchFile {
        return
    } catch {
        throw ScriptFailure("ERROR: Could not remove \(url.path): \(error.localizedDescription)")
    }
}

/// Refuses work directories that would be dangerous to empty: `/`, the home
/// folder, or anything inside the checkout.
public func refuseUnsafePath(_ url: URL, label: String, insideOf protectedRoot: URL? = nil) throws {
    let path = canonicalPath(url)
    let home = canonicalPath(FileManager.default.homeDirectoryForCurrentUser)
    if path == "/" || path == home {
        throw ScriptFailure("ERROR: Refusing to use unsafe \(label): \(path)")
    }
    if let protectedRoot {
        let root = canonicalPath(protectedRoot)
        if path == root || path.hasPrefix(root + "/") {
            throw ScriptFailure("ERROR: Refusing to use unsafe \(label): \(path)")
        }
    }
}

/// The path with symbolic links resolved, including those above a last part
/// that doesn't exist yet, which `resolvingSymlinksInPath` leaves alone.
private func canonicalPath(_ url: URL) -> String {
    var existing = url.standardizedFileURL
    var missing: [String] = []
    while !existing.exists, existing.path != "/" {
        missing.insert(existing.lastPathComponent, at: 0)
        existing.deleteLastPathComponent()
    }
    return missing.reduce(existing.resolvingSymlinksInPath()) { $0.appending(path: $1) }.path
}

/// A new empty temporary directory, removed when the value is released.
public final class TemporaryDirectory {
    public let url: URL

    public init(prefix: String) throws {
        url = FileManager.default.temporaryDirectory.appending(path: "\(prefix).\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

/// Downloads a URL's bytes, failing on any HTTP error, like `curl -fsSL`.
public func download(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
    var request = URLRequest(url: url)
    for (name, value) in headers {
        request.setValue(value, forHTTPHeaderField: name)
    }
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        throw ScriptFailure("ERROR: Download failed with HTTP \(status): \(url.absoluteString)")
    }
    return data
}
