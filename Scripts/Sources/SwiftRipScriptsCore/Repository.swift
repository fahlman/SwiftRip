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
        try Tool.run("git", ["-C", root.path] + arguments, environment: environment)
    }

    public func gitOutput(_ arguments: [String]) throws -> String {
        try Tool.output("git", ["-C", root.path] + arguments)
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

/// Refuses work directories that would be dangerous to empty: `/`, the home
/// folder, or anything inside the checkout.
public func refuseUnsafePath(_ url: URL, label: String, insideOf protectedRoot: URL? = nil) throws {
    let path = url.standardizedFileURL.resolvingSymlinksInPath().path
    let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.resolvingSymlinksInPath().path
    if path == "/" || path == home {
        throw ScriptFailure("ERROR: Refusing to use unsafe \(label): \(path)")
    }
    if let protectedRoot {
        let root = protectedRoot.standardizedFileURL.resolvingSymlinksInPath().path
        if path == root || path.hasPrefix(root + "/") {
            throw ScriptFailure("ERROR: Refusing to use unsafe \(label): \(path)")
        }
    }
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
