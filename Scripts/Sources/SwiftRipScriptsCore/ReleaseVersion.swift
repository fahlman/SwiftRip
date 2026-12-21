import Foundation

/// The version, build number and tag of a release an update job is preparing,
/// read from the project file or requested on the command line.
public struct ReleaseVersion: Sendable {
    public let version: DottedVersion
    public let build: Int

    public var tag: String { "v\(version)" }

    /// Plans the release after the one in `projectText`. `next` picks the
    /// version when none was requested.
    public init(after projectText: String, requested: String?, next: (DottedVersion) -> DottedVersion) throws {
        guard let current = ProjectFile.setting("MARKETING_VERSION", in: projectText).flatMap(DottedVersion.init) else {
            throw ScriptFailure("ERROR: Could not read MARKETING_VERSION.")
        }
        guard let currentBuild = ProjectFile.setting("CURRENT_PROJECT_VERSION", in: projectText).flatMap({ Int($0) }) else {
            throw ScriptFailure("ERROR: Current project version is not numeric.")
        }
        let planned: DottedVersion? = if let requested { DottedVersion(requested) } else { next(current) }
        guard let planned, planned.isAppVersion else {
            throw ScriptFailure.usage("ERROR: Invalid SwiftRip release version: \(requested ?? current.description)")
        }
        version = planned
        build = currentBuild + 1
    }
}

public extension Repository {
    /// Fails if the release's tag is already used here or on GitHub. Update
    /// jobs check before changing anything, since they push the commit first
    /// and a tag that can't be created would leave it on the branch untagged.
    func requireUnusedTag(_ release: ReleaseVersion) throws {
        let reference = "refs/tags/\(release.tag)"
        if Tool.succeeds("git", ["rev-parse", "--verify", reference], in: root) {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists locally: \(release.tag)")
        }
        if try !gitOutput(["ls-remote", "--tags", "origin", reference]).isEmpty {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists remotely: \(release.tag)")
        }
    }

    /// Commits an update's files, pushes them to `branch`, then pushes the
    /// release tag that starts the release workflow.
    func commitAndTag(_ release: ReleaseVersion, files: [URL], message: String, author: String, branch: String) throws {
        try git(["add", "--"] + files.map(\.path))
        try git(["config", "user.name", author])
        try git(["config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com"])
        try git(["commit", "-m", message])
        try git(["push", "origin", "HEAD:\(branch)"])
        try git(["tag", "-a", release.tag, "-m", "SwiftRip \(release.version)"])
        try git(["push", "origin", release.tag])
    }
}
