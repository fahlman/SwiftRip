import Foundation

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

    /// The commit checked out here, which has to be all there is: unfinished work would
    /// be in a build but not in its source.
    func cleanCommit() throws -> String {
        let changes = try gitOutput(["status", "--porcelain", "--untracked-files=normal"])
        if !changes.isEmpty {
            throw ScriptFailure("ERROR: The SwiftRip checkout has changes. This needs a clean one.\n\(changes)")
        }
        return try gitOutput(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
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
