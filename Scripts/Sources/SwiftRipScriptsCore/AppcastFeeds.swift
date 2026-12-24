import Foundation

/// The Sparkle feeds published on GitHub Pages.
public enum AppcastFeeds {
    /// `appcast-arm64.xml` serves released builds whose SUFeedURL still names the
    /// architecture-specific feed; new builds use `appcast.xml`.
    public static let fileNames = ["appcast.xml", "appcast-arm64.xml"]

    private static let branch = "gh-pages"

    /// Publishes a release, then the appcast that offers it to users.
    ///
    /// The feeds change in a new clone, so nobody's unfinished work can be in the way
    /// or go out with them. They're committed there before `publishRelease` is called,
    /// so only pushing that commit is left to fail once the release is out. If either
    /// fails, nothing after it happens.
    public static func publish(
        _ appcast: URL,
        message: String,
        to remote: String,
        environment: [String: String] = [:],
        publishRelease: () throws -> Void
    ) throws {
        // SwiftRip refuses a feed or download that isn't signed with its own key. Sparkle's
        // tool only warns about that. It signs neither if it has no key, and only the feed if
        // it has another one.
        let feed = try appcast.readText()
        guard feed.contains(" sparkle:edSignature=\""), feed.contains("<!-- sparkle-signatures:") else {
            throw ScriptFailure("ERROR: The appcast isn't signed with SwiftRip's key. Nothing was published.")
        }

        try withTemporaryDirectory(prefix: "swiftrip-pages") { folder in
            let pages = folder.appending(path: branch)
            do {
                try Tool.run(
                    "git", ["clone", "--branch", branch, "--single-branch", remote, pages.path],
                    environment: environment
                )
            } catch {
                throw ScriptFailure("ERROR: Could not clone the existing \(branch) publishing branch.")
            }
            // Git also clones a tag with that name, which GitHub Pages doesn't publish.
            let cloned = Tool.outputIfSuccessful("git", ["symbolic-ref", "HEAD"], in: pages)
            guard cloned == "refs/heads/\(branch)\n" else {
                throw ScriptFailure("ERROR: \(branch) is a tag, not the publishing branch.")
            }

            try Data().write(to: pages.appending(path: ".nojekyll"))
            for name in fileNames {
                try OutputFile(pages.appending(path: name), madeFrom: appcast).replace(with: appcast)
            }

            try Tool.run("git", ["add", ".nojekyll"] + fileNames, in: pages)
            let isCurrent = Tool.succeeds("git", ["diff", "--cached", "--quiet"], in: pages)
            if !isCurrent {
                let name = environmentValue("GIT_AUTHOR_NAME") ?? "SwiftRip Release Automation"
                let email = environmentValue("GIT_AUTHOR_EMAIL") ?? "actions@users.noreply.github.com"
                try Tool.run("git", ["config", "user.name", name], in: pages)
                try Tool.run("git", ["config", "user.email", email], in: pages)
                try Tool.run("git", ["commit", "-m", message], in: pages)
            }
            let commit = try Repository(root: pages).head()

            try publishRelease()

            if isCurrent {
                say("GitHub Pages appcasts are already current.")
                return
            }
            do {
                // By address: git can be set to give a clone's remote another name.
                try Tool.run(
                    "git", ["push", "--no-follow-tags", remote, "\(commit):refs/heads/\(branch)"],
                    environment: environment, in: pages
                )
            } catch {
                throw ScriptFailure("ERROR: The GitHub release is out, but its appcast could not be pushed, so Sparkle doesn't offer it yet.")
            }
        }
    }
}
