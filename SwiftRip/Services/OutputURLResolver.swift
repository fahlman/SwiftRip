//
//  OutputURLResolver.swift
//  SwiftRip
//

import Foundation

nonisolated struct OutputURLResolver {
    private static let maximumNumberedCandidate = 10_000

    let fileManager: FileManager

    func availableURL(for url: URL) -> URL {
        candidateURLs(for: url).first { !fileManager.fileExists(atPath: $0.path) } ?? url
    }

    /// Where the movie of a rip that failed goes, so nobody takes it for a whole one.
    static func incompleteURL(for url: URL) -> URL {
        let baseName = url.deletingPathExtension().lastPathComponent

        return url
            .deletingLastPathComponent()
            .appendingPathComponent(AppStrings.incompleteMovieName(baseName))
            .appendingPathExtension(url.pathExtension)
    }

    /// The URL itself, then numbered names, then one that nothing else can have.
    func candidateURLs(for url: URL) -> some Sequence<URL> {
        let directoryURL = url.deletingLastPathComponent()
        let fileExtension = url.pathExtension
        let baseName = url.deletingPathExtension().lastPathComponent

        return (1...Self.maximumNumberedCandidate + 1).lazy.map { number in
            guard number > 1 else { return url }

            let suffix = number > Self.maximumNumberedCandidate ? UUID().uuidString : String(number)
            return directoryURL
                .appendingPathComponent("\(baseName) \(suffix)")
                .appendingPathExtension(fileExtension)
        }
    }
}
