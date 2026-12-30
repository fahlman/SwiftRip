import SwiftRipScriptsCore

/// Runs the fast check on its own, as CI does.
enum FastCheckCommand {
    static let usage = """
    Usage: Scripts/swiftrip-script fast-check [options]

    Fetch the bundled tools, analyze SwiftRip, run its unit tests, compile its
    screen tests and check its copy of Sparkle's license. If the
    tools can't be fetched, the rest still runs, without the checks that need
    them. The last line says which it was.

    Options:
      --derived-data-path PATH   Where Xcode builds; defaults to its own folder.
    """

    struct Options {
        var derivedDataPath: String?

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--derived-data-path": options.derivedDataPath = try arguments.value(for: argument)
                case "-h", "--help":
                    print(usage)
                    return nil
                default: try OptionParsing.unknown(argument, usage: usage)
                }
            }
            return options
        }
    }
}
