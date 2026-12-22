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
public func createEmptyWorkDirectory(_ url: URL, label: String, apartFrom protected: [URL]) throws {
    try refuseUnsafePath(url, label: label, apartFrom: protected)
    try removeTreeIfPresent(url)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
}

/// Removes a file or folder with everything in it, failing only if it's there and
/// can't be removed. Only for work directories the scripts own and what's in them.
/// Anywhere else, use `removeFileIfPresent`.
public func removeTreeIfPresent(_ url: URL) throws {
    do {
        try FileManager.default.removeItem(at: url)
    } catch CocoaError.fileNoSuchFile {
        return
    } catch {
        throw ScriptFailure("ERROR: Could not remove \(url.path): \(error.localizedDescription)")
    }
}

/// Removes a file so a new one can take its name, like `rm -f`. A folder with that
/// name is someone else's, so this fails and leaves it alone.
public func removeFileIfPresent(_ url: URL) throws {
    guard unlink(url.path) != 0 else { return }
    let code = errno
    guard code != ENOENT else { return }
    throw ScriptFailure("ERROR: Could not remove \(url.path): \(String(cString: strerror(code)))")
}

/// Refuses a work directory that would be dangerous to empty: one that is or holds
/// the home folder, or that is, holds or is inside any of the `protected` folders.
public func refuseUnsafePath(_ url: URL, label: String, apartFrom protected: [URL]) throws {
    let home = FileManager.default.homeDirectoryForCurrentUser
    if holds(url, home) || protected.contains(where: { holds(url, $0) || holds($0, url) }) {
        throw ScriptFailure("ERROR: Refusing to use unsafe \(label): \(canonicalPath(url))")
    }
}

/// Whether `inner` is `outer` or is inside it. Comparing paths covers folders that
/// don't exist yet. Comparing the folders themselves covers other spellings of the
/// same one, such as in another case.
private func holds(_ outer: URL, _ inner: URL) -> Bool {
    let outerPath = canonicalPath(outer)
    let innerPath = canonicalPath(inner)
    if outerPath == "/" || innerPath == outerPath || innerPath.hasPrefix(outerPath + "/") {
        return true
    }
    guard let outerIdentity = FileIdentity(path: outerPath) else { return false }

    var folder = URL(fileURLWithPath: innerPath)
    while folder.path != "/" {
        if FileIdentity(path: folder.path) == outerIdentity {
            return true
        }
        folder.deleteLastPathComponent()
    }
    return false
}

/// What makes a file or folder the same one, whatever path led to it.
private struct FileIdentity: Equatable {
    let device: dev_t
    let number: ino_t

    init?(path: String) {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        device = info.st_dev
        number = info.st_ino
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
