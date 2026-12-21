import Foundation

/// A failure that ends a script with a message and an exit status.
public struct ScriptFailure: Error, CustomStringConvertible, Equatable {
    public var message: String
    public var exitCode: Int32

    public init(_ message: String, exitCode: Int32 = 1) {
        self.message = message
        self.exitCode = exitCode
    }

    public var description: String { message }

    /// Exit status for a bad command line, matching the shell scripts' `exit 64`.
    public static func usage(_ message: String) -> ScriptFailure {
        ScriptFailure(message, exitCode: 64)
    }
}

/// Runs other tools. Every call waits for the tool to finish, so callers see
/// results in order, as the shell scripts did.
public enum Tool {
    /// Runs a tool with its output shown, and fails if it exits nonzero.
    public static func run(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        in directory: URL? = nil,
        input: Data? = nil
    ) throws {
        let status = try launch(executable, arguments, environment: environment, in: directory, input: input, captureOutput: false).status
        if status != 0 {
            throw ScriptFailure("\(display(executable, arguments)) failed with exit status \(status).", exitCode: status)
        }
    }

    /// Runs a tool, returning its standard output, and fails if it exits nonzero.
    /// Standard error stays visible.
    public static func output(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        in directory: URL? = nil,
        input: Data? = nil
    ) throws -> String {
        let result = try launch(executable, arguments, environment: environment, in: directory, input: input, captureOutput: true)
        if result.status != 0 {
            throw ScriptFailure("\(display(executable, arguments)) failed with exit status \(result.status).", exitCode: result.status)
        }
        return result.output
    }

    /// Runs a tool quietly and reports whether it succeeded.
    public static func succeeds(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        in directory: URL? = nil
    ) -> Bool {
        let result = try? launch(executable, arguments, environment: environment, in: directory, input: nil, captureOutput: true, quiet: true)
        return result?.status == 0
    }

    /// Runs a tool quietly and returns its standard output, or nil if it failed.
    public static func outputIfSuccessful(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String] = [:],
        in directory: URL? = nil
    ) -> String? {
        guard let result = try? launch(executable, arguments, environment: environment, in: directory, input: nil, captureOutput: true, quiet: true),
              result.status == 0 else {
            return nil
        }
        return result.output
    }

    /// Whether a command is available: an executable path, or a name on PATH.
    public static func isAvailable(_ command: String) -> Bool {
        if command.hasPrefix("/") {
            return FileManager.default.isExecutableFile(atPath: command)
        }
        return succeeds("/usr/bin/which", [command])
    }

    private static func launch(
        _ executable: String,
        _ arguments: [String],
        environment: [String: String],
        in directory: URL?,
        input: Data?,
        captureOutput: Bool,
        quiet: Bool = false
    ) throws -> (status: Int32, output: String) {
        let process = Process()
        // Bare names are looked up on PATH, like the shell did.
        if executable.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [executable] + arguments
        }
        if !environment.isEmpty {
            process.environment = ProcessInfo.processInfo.environment.merging(environment) { _, new in new }
        }
        if let directory {
            process.currentDirectoryURL = directory
        }

        let outputPipe = Pipe()
        if captureOutput {
            process.standardOutput = outputPipe
        }
        if quiet {
            process.standardError = FileHandle.nullDevice
        }
        let inputPipe = Pipe()
        if input != nil {
            process.standardInput = inputPipe
        }

        do {
            try process.run()
        } catch {
            throw ScriptFailure("Could not start \(executable): \(error.localizedDescription)")
        }
        if let input {
            inputPipe.fileHandleForWriting.write(input)
            try? inputPipe.fileHandleForWriting.close()
        }
        // Read before waiting so a large output can't fill the pipe and stall the tool.
        let data = captureOutput ? outputPipe.fileHandleForReading.readDataToEndOfFile() : Data()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// Names a failed command without its options, whose values can be
    /// passwords or tokens: `xcrun notarytool submit`, never what follows.
    private static func display(_ executable: String, _ arguments: [String]) -> String {
        ([executable] + arguments.prefix { !$0.hasPrefix("-") }.prefix(3)).joined(separator: " ")
    }
}

/// Environment that gives git a GitHub token as an HTTP header, so the token
/// never lands in a remote URL, an argument list or a log.
public func gitAuthorization(token: String) -> [String: String] {
    let credentials = Data("x-access-token:\(token)".utf8).base64EncodedString()
    return [
        "GIT_CONFIG_COUNT": "1",
        "GIT_CONFIG_KEY_0": "http.https://github.com/.extraheader",
        "GIT_CONFIG_VALUE_0": "AUTHORIZATION: basic \(credentials)"
    ]
}

/// Reads a script's command-line options in order.
public struct Arguments {
    private var remaining: [String]

    public init(_ arguments: [String]) {
        remaining = arguments
    }

    public mutating func next() -> String? {
        remaining.isEmpty ? nil : remaining.removeFirst()
    }

    /// The value after an option such as `--version`.
    public mutating func value(for option: String) throws -> String {
        guard let value = next(), !value.hasPrefix("--") || value == "-" else {
            throw ScriptFailure.usage("ERROR: \(option) needs a value.")
        }
        return value
    }
}

/// Requires a value the script can't work without.
public func require(_ value: String, named name: String) throws -> String {
    if value.isEmpty {
        throw ScriptFailure("ERROR: Missing required value: \(name)")
    }
    return value
}

/// Prints a line now; scripts run long steps between lines.
public func say(_ line: String = "") {
    print(line)
    fflush(stdout)
}

/// The process environment.
public let environment = ProcessInfo.processInfo.environment

/// An environment value, treating an empty string as unset.
public func environmentValue(_ name: String) -> String? {
    guard let value = environment[name], !value.isEmpty else { return nil }
    return value
}
