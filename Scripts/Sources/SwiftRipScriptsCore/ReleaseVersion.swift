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

/// The GitHub repository that gets SwiftRip's releases.
public enum ReleaseRepository {
    /// Its owner and name.
    public static let name = environmentValue("SWIFTRIP_GITHUB_REPO") ?? "fahlman/SwiftRip"

    /// Where git finds it. Scripts use this, since a checkout's `origin` can be
    /// another repository.
    public static var remote: String { "https://github.com/\(name).git" }
}

public extension Repository {
    /// The commit that a branch or tag names in another repository, or nil if there's
    /// none. Fails if the repository can't be read.
    static func commit(of reference: String, at remote: String, in directory: URL? = nil) throws -> String? {
        let output = try Tool.output(
            "git", ["ls-remote", remote, reference, "\(reference)^{}"],
            environment: ["GIT_TERMINAL_PROMPT": "0"], in: directory
        )
        var commits: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: "\t").map(String.init)
            if fields.count == 2 { commits[fields[1]] = fields[0] }
        }
        // An annotated tag is an object of its own. The second name is its commit.
        return commits["\(reference)^{}"] ?? commits[reference]
    }

    /// The commit checked out here.
    func head() throws -> String {
        try gitOutput(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The commit checked out here, which has to be all there is: unfinished work would
    /// be in a build but not in its source.
    func cleanCommit() throws -> String {
        let changes = try gitOutput(["status", "--porcelain", "--untracked-files=normal"])
        if !changes.isEmpty {
            throw ScriptFailure("ERROR: The SwiftRip checkout has changes. This needs a clean one.\n\(changes)")
        }
        return try head()
    }

    /// Commits these files on top of `start` and returns that commit, the only one to
    /// publish: what's checked out can change again. Fails if someone else committed or
    /// checked out something since `start`. Their changes, staged or not, stay as they are.
    func commit(_ files: [URL], onto start: String, message: String, identity: [String]) throws -> String {
        let moved = ScriptFailure("ERROR: Another commit was checked out since \(start). Nothing was pushed.")
        guard try head() == start else { throw moved }

        // Naming the files leaves out what else is staged. Git has to know new ones.
        let paths = files.map(\.path)
        try git(["add", "--"] + paths)
        try git(identity + ["commit", "-m", message, "--"] + paths)

        let commit = try head()
        guard try gitOutput(["rev-parse", "\(commit)^@"]) == "\(start)\n" else { throw moved }
        return commit
    }

    /// The commit to release under `tag`. If the tag is already published, it has to
    /// name this commit, or the release's source wouldn't be what it was built from.
    func releaseCommit(tag: String, remote: String) throws -> String {
        let commit = try cleanCommit()
        if let tagged = try Self.commit(of: "refs/tags/\(tag)", at: remote, in: root), tagged != commit {
            throw ScriptFailure("ERROR: \(tag) is \(tagged), but \(commit) is checked out.")
        }
        return commit
    }
}

/// A checkout that an update job can change, commit and release.
///
/// Only this pushes an update. Making one checks that nothing else can go out with it:
/// the checkout is clean and has no commits the published branch doesn't, and the
/// release's tag and notes are new. Someone can still work in the checkout while the
/// update is made and tested, so releasing takes only the update's own files.
public struct ReleaseCheckout {
    private let releaseNotes: URL
    private let repository: Repository
    private let release: ReleaseVersion
    private let remote: String
    private let branch: String
    private let isDryRun: Bool
    /// The commit the update is made from.
    private let start: String

    /// A dry run pushes nothing, so it can start from any commit.
    public init(
        _ repository: Repository,
        release: ReleaseVersion,
        remote: String = ReleaseRepository.remote,
        branch: String,
        isDryRun: Bool = false
    ) throws {
        start = try repository.cleanCommit()
        if !isDryRun {
            let published = try Repository.commit(of: "refs/heads/\(branch)", at: remote, in: repository.root)
            if published != start {
                throw ScriptFailure("ERROR: An update has to start from \(branch) as published: \(published ?? "missing"). \(start) is checked out.")
            }
        }

        // The commit is pushed before the tag, so a tag that can't be created would
        // leave the update on the branch without its release.
        let tag = "refs/tags/\(release.tag)"
        if Tool.succeeds("git", ["rev-parse", "--verify", tag], in: repository.root) {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists locally: \(release.tag)")
        }
        if try Repository.commit(of: tag, at: remote, in: repository.root) != nil {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists remotely: \(release.tag)")
        }

        releaseNotes = repository.releaseNotesDirectory.appending(path: "\(release.tag).md")
        if releaseNotes.exists {
            throw ScriptFailure("ERROR: Release notes already exist: \(releaseNotes.path)")
        }

        self.repository = repository
        self.release = release
        self.remote = remote
        self.branch = branch
        self.isDryRun = isDryRun
    }

    /// Writes the release's notes.
    public func writeReleaseNotes(_ text: String) throws {
        try FileManager.default.createDirectory(at: repository.releaseNotesDirectory, withIntermediateDirectories: true)
        try releaseNotes.writeText(text)
    }

    /// Commits the notes and an update's other files, pushes that commit, then pushes
    /// the release tag that starts the release workflow. A dry run does none of it.
    public func release(files: [URL], message: String, author: String) throws {
        if isDryRun {
            say("Dry run complete; no commit or release tag was created.")
            return
        }

        // Named for these commands only, so the checkout's own settings stay.
        let identity = [
            "-c", "user.name=\(author)",
            "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com"
        ]
        let update = try repository.commit(files + [releaseNotes], onto: start, message: message, identity: identity)
        try push("\(update):refs/heads/\(branch)")
        try repository.git(identity + ["tag", "-a", release.tag, "-m", "SwiftRip \(release.version)", update])
        try push("refs/tags/\(release.tag)")
        say("Update committed and release tag pushed: \(release.tag)")
    }

    /// Pushes one reference and nothing else. Git can be set to add the checkout's
    /// other tags to every push, and a version tag starts the release workflow.
    private func push(_ reference: String) throws {
        try repository.git(["push", "--no-follow-tags", remote, reference])
    }
}
