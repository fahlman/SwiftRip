import Foundation
import SwiftRipScriptsCore

let usage = """
Usage: Scripts/swiftrip-script COMMAND [options]

Commands:
  validate-repo              Check whitespace, tracked files, shell syntax and JSON.
  fast-check                 Fetch the bundled tools, analyze and run the unit tests.
  release-zip                Build, sign, notarize and package SwiftRip.app as a ZIP.
  release-sparkle            Package, publish a GitHub release and the Sparkle appcast.
  consume-sparkle-update     Open a pull request that moves to the latest Sparkle release.
  consume-tools-update       Open a pull request that takes a SwiftRip-Tools package.
  signed-sandbox-rip-smoke   Preflight a signed app before a manual DVD rip.

Run a command with --help for its options.
"""

var arguments = Arguments(Array(CommandLine.arguments.dropFirst()))
let repository = Repository.current()

do {
    switch arguments.next() {
    case "validate-repo":
        try RepositoryValidation.run(repository)
    case "fast-check":
        guard let options = try FastCheckCommand.Options.parse(&arguments) else { break }
        try await FastCheck.run(repository, derivedDataPath: options.derivedDataPath)
    case "release-zip":
        guard let options = try ReleaseZip.Options.parse(&arguments) else { break }
        _ = try withTemporaryDirectory(prefix: "swiftrip-release") {
            try ReleaseZip(options: options, repository: repository).run(in: $0)
        }
    case "release-sparkle":
        guard let options = try ReleaseSparkle.Options.parse(&arguments) else { break }
        try ReleaseSparkle(options: options, repository: repository).run()
    case "consume-sparkle-update":
        guard let options = try ConsumeSparkleUpdate.Options.parse(&arguments) else { break }
        try await ConsumeSparkleUpdate(options: options, repository: repository).run()
    case "consume-tools-update":
        guard let options = try ConsumeToolsUpdate.Options.parse(&arguments) else { break }
        try await ConsumeToolsUpdate(options: options, repository: repository).run()
    case "signed-sandbox-rip-smoke":
        guard let options = try SignedSandboxRipSmoke.Options.parse(&arguments) else { break }
        try SignedSandboxRipSmoke(options: options).run()
    case "-h", "--help", "help":
        print(usage)
    case let command?:
        throw ScriptFailure.usage("ERROR: Unknown command: \(command)\n\n\(usage)")
    case nil:
        throw ScriptFailure.usage(usage)
    }
} catch let failure as ScriptFailure {
    FileHandle.standardError.write(Data((failure.message + "\n").utf8))
    exit(failure.exitCode)
} catch {
    FileHandle.standardError.write(Data("ERROR: \(error)\n".utf8))
    exit(1)
}

/// Shared handling for unknown options. Each command's `Options.parse`
/// returns nil after printing help, so the command doesn't run.
enum OptionParsing {
    static func unknown(_ option: String, usage: String) throws -> Never {
        throw ScriptFailure.usage("ERROR: Unknown option: \(option)\n\n\(usage)")
    }
}
