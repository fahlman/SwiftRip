//
//  RipLog.swift
//  SwiftRip
//

import Foundation

/// One rip's log. Its text is only in the file, because it grows for as long as the
/// rip runs.
actor RipLog {
    nonisolated let url: URL
    private let startedAt: Date
    private let now: @Sendable () -> Date
    /// False if the file couldn't be created. One at `url` is then someone else's.
    private var hasFile = false
    /// Kept from then on, since from there the file is missing or incomplete, even if
    /// later writes succeed.
    private var firstFailure: Error?

    /// Creates the log's file in `directoryURL`, with what's known before the rip starts.
    init(
        plan: RipPlan,
        configuration: RipConfiguration,
        directoryURL: URL,
        now: @escaping @Sendable () -> Date
    ) async {
        let startedAt = now()
        self.startedAt = startedAt
        self.now = now
        url = Self.availableURL(for: plan.request.input, startedAt: startedAt, in: directoryURL)

        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            let header = Self.header(plan: plan, configuration: configuration, startedAt: startedAt)
            try Data(header.utf8).write(to: url, options: .withoutOverwriting)
            hasFile = true
        } catch {
            firstFailure = error
        }
    }

    /// Where the log is, or why there isn't a complete one.
    var status: String {
        if let firstFailure {
            return AppStrings.couldNotWriteLog(firstFailure.localizedDescription)
        }

        return AppStrings.logSaved(to: url.path)
    }

    /// Opens the file each time, so a log that's moved or deleted during the rip is noticed.
    func append(_ text: String) {
        guard hasFile, !text.isEmpty else { return }

        do {
            let handle = try FileHandle(forWritingTo: url)
            defer {
                try? handle.close()
            }

            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        } catch {
            firstFailure = firstFailure ?? error
        }
    }

    func appendLine(_ line: String) {
        append("\(line)\n")
    }

    /// Appends a line with a blank one before it.
    func appendParagraph(_ line: String) {
        append("\n\(line)\n")
    }

    func appendExitCode(_ exitCode: Int32) {
        appendParagraph(AppStrings.ripLogExitCode(exitCode))
    }

    func appendOutcome(_ outcome: String) {
        let finishedAt = now()
        let elapsedSeconds = max(finishedAt.timeIntervalSince(startedAt), 0)
        appendLine("""
        \(AppStrings.ripLogOutcome(outcome))
        \(AppStrings.ripLogFinished(Self.timestamp(finishedAt)))
        \(AppStrings.ripLogElapsed(AppStrings.ripLogElapsedSeconds(elapsedSeconds)))
        """)
    }

    /// A name no log has yet, even if the last one began in the same second.
    private static func availableURL(for dvd: DVDVolume, startedAt: Date, in directoryURL: URL) -> URL {
        let safeName = dvd.name
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: "-")

        let fileName = "\(safeName.isEmpty ? AppStrings.ripLogFallbackDVDName : safeName)-\(FileNameDate.second(startedAt)).log"
        return OutputURLResolver(fileManager: .default)
            .availableURL(for: directoryURL.appendingPathComponent(fileName))
    }

    private static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func header(plan: RipPlan, configuration: RipConfiguration, startedAt: Date) -> String {
        let input = plan.request.input
        let executablePath = configuration.handBrakeCLIPath

        return """
        \(AppStrings.ripLogTitle(appName: RipConfiguration.appName))
        \(AppStrings.ripLogApp(appName: RipConfiguration.appName, version: appVersionText))
        \(AppStrings.ripLogStarted(timestamp(startedAt)))
        \(AppStrings.ripLogDVD(input.name))
        \(AppStrings.ripLogInput(input.path))
        \(AppStrings.ripLogOutput(plan.request.outputURL.path))
        \(AppStrings.ripLogHandBrakeCLI(executablePath))
        \(AppStrings.ripLogLibdvdcss(configuration.libdvdcssPath))
        \(AppStrings.ripLogPreset(configuration.presetURL.path))
        \(AppStrings.ripLogCommand(executablePath: executablePath, arguments: plan.arguments.joined(separator: " ")))

        """
    }

    private static var appVersionText: String {
        let infoDictionary = Bundle.main.infoDictionary
        let version = infoDictionary?["CFBundleShortVersionString"] as? String
        let build = infoDictionary?["CFBundleVersion"] as? String

        switch (version, build) {
        case let (.some(version), .some(build)):
            return "\(version) (\(build))"
        case let (.some(version), .none):
            return version
        case let (.none, .some(build)):
            return AppStrings.build(build)
        case (.none, .none):
            return AppStrings.versionUnknown
        }
    }
}
