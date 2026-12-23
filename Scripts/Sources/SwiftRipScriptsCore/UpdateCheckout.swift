import Foundation

/// A checkout that an update job can change and propose as a pull request.
///
/// Only this pushes an update, and only to a branch of the update's own. It reaches
/// `main` through review, and releasing it is a separate decision.
public struct UpdateCheckout {
    private let repository: Repository
    private let branch: String
    private let remote: String
    private let isDryRun: Bool
    /// The commit the update is made from.
    private let start: String

    /// Checks that nothing else can go out with the update: the checkout is clean and has
    /// no commits the published `main` doesn't. Nil if the update was proposed before.
    /// `name` tells it from other updates, as in `sparkle-2.9.1`.
    ///
    /// A dry run pushes nothing, so it can start from any commit.
    public init?(
        _ repository: Repository,
        name: String,
        remote: String = ReleaseRepository.remote,
        isDryRun: Bool = false,
        hasPullRequest: (_ branch: String) throws -> Bool = { try PullRequest.exists(for: $0) }
    ) throws {
        let branch = "automation/\(name)"
        let start = try repository.cleanCommit()
        if !isDryRun {
            let published = try Repository.commit(of: "refs/heads/main", at: remote, in: repository.root)
            if published != start {
                throw ScriptFailure("ERROR: An update has to start from main as published: \(published ?? "missing"). \(start) is checked out.")
            }
            if try Repository.commit(of: "refs/heads/\(branch)", at: remote, in: repository.root) != nil {
                // Fails every time, or one failed attempt would look like an update that's waiting.
                guard try hasPullRequest(branch) else {
                    throw ScriptFailure("ERROR: This update is on the branch \(branch), but it has no pull request. Open one by hand, or delete that branch to propose the update again.")
                }
                say("This update is already on the branch \(branch). To propose it again, delete that branch first.")
                return nil
            }
            // From the start, so a failed update isn't left on `main` here.
            try repository.git(["switch", "--quiet", "--create", branch])
        }

        self.repository = repository
        self.branch = branch
        self.remote = remote
        self.isDryRun = isDryRun
        self.start = start
    }

    /// Commits an update's files, pushes them to its branch and opens its pull request.
    /// A dry run does none of it.
    public func propose(
        files: [URL],
        title: String,
        description: String,
        author: String,
        openPullRequest: (PullRequest) throws -> Void = { try $0.open() }
    ) throws {
        if isDryRun {
            say("Dry run complete; nothing was committed or pushed.")
            return
        }

        // Named for this command only, so the checkout's own settings stay.
        let identity = [
            "-c", "user.name=\(author)",
            "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com"
        ]
        let update = try repository.commit(files, onto: start, message: title, identity: identity)
        // Git can be set to add the checkout's tags to every push, and a version tag
        // starts the release workflow.
        try repository.git(["push", "--no-follow-tags", remote, "\(update):refs/heads/\(branch)"])

        do {
            try openPullRequest(PullRequest(branch: branch, title: title, description: description))
        } catch {
            throw ScriptFailure("ERROR: The update is on the branch \(branch), but its pull request could not be opened. Open it by hand.\n\(error)")
        }
        say("Pull request opened from \(branch).")
    }
}

public struct PullRequest: Equatable, Sendable {
    public var branch: String
    public var title: String
    public var description: String

    /// Whether one was ever opened from the branch, even if it's closed by now.
    public static func exists(for branch: String) throws -> Bool {
        let count = try Tool.output("gh", [
            "pr", "list", "--repo", ReleaseRepository.name, "--head", branch, "--state", "all",
            "--json", "number", "--jq", "length"
        ])
        return count.trimmingCharacters(in: .whitespacesAndNewlines) != "0"
    }

    /// Asks for the branch to be merged into `main`, with whatever account `gh` uses.
    public func open() throws {
        try Tool.run("gh", [
            "pr", "create", "--repo", ReleaseRepository.name, "--base", "main", "--head", branch,
            "--title", title, "--body", description
        ])
    }
}
