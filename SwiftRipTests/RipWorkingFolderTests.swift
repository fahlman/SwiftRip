//
//  RipWorkingFolderTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipWorkingFolderTests {
    private let fileManager = FileManager.default

    /// Everything a working folder may delete rests on this rip having created it.
    @Test func aFolderThatAlreadyExistsIsNeverUsed() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let movieURL = RipWorkingFolder.movieURL(for: testEnvironment.outputURL)
        #expect(movieURL != RipWorkingFolder.movieURL(for: testEnvironment.outputURL))
        #expect(movieURL.lastPathComponent == "Movie.m4v")

        _ = try RipWorkingFolder(creatingFolderFor: movieURL, fileManager: fileManager)
        #expect(throws: CocoaError.self) {
            try RipWorkingFolder(creatingFolderFor: movieURL, fileManager: fileManager)
        }
    }

    /// A broken link looks like a free name, but moving a file there would replace it.
    @Test func aMovieThatCannotBeMovedStaysInItsFolder() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        try fileManager.createSymbolicLink(
            at: testEnvironment.outputURL,
            withDestinationURL: testEnvironment.rootURL.appendingPathComponent("Missing.m4v")
        )
        let workingFolder = try makeWorkingFolder(for: testEnvironment.outputURL, movie: "movie")

        guard case .notMoved(workingFolder.movieURL, _) = workingFolder.moveMovie(to: testEnvironment.outputURL) else {
            Issue.record("Expected the movie to stay in its folder")
            return
        }
        #expect(try String(contentsOf: workingFolder.movieURL, encoding: .utf8) == "movie")
        #expect(try fileManager.destinationOfSymbolicLink(atPath: testEnvironment.outputURL.path).hasSuffix("Missing.m4v"))
    }

    /// People can see the folder, so files that aren't the rip's can be in it.
    @Test func otherFilesInTheFolderAreKept() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let moved = try makeWorkingFolder(for: testEnvironment.outputURL, movie: "movie")
        let besideMoved = try addFile(besideMovieIn: moved)
        #expect(moved.moveMovie(to: testEnvironment.outputURL) == .moved(testEnvironment.outputURL))
        #expect(try String(contentsOf: besideMoved, encoding: .utf8) == "someone's file")

        let stopped = try makeWorkingFolder(for: testEnvironment.outputURL, movie: "movie")
        let besideStopped = try addFile(besideMovieIn: stopped)
        #expect(stopped.deleteMovie() == .deletedMovie(stopped.movieURL))
        #expect(!fileManager.fileExists(atPath: stopped.movieURL.path))
        #expect(try String(contentsOf: besideStopped, encoding: .utf8) == "someone's file")
    }

    @Test func aFolderWithoutAMovieIsRemoved() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        #expect(try makeWorkingFolder(for: testEnvironment.outputURL, movie: nil)
            .moveMovie(to: testEnvironment.outputURL) == .noMovie)
        #expect(try makeWorkingFolder(for: testEnvironment.outputURL, movie: nil).deleteMovie() == .noMovie)
        #expect(testEnvironment.outputPaths.isEmpty)
    }

    @Test func aMovieThatCannotBeDeletedIsReported() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let workingFolder = try makeWorkingFolder(for: testEnvironment.outputURL, movie: "movie")
        let folderPath = workingFolder.movieURL.deletingLastPathComponent().path
        try fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folderPath)
        let cleanup = workingFolder.deleteMovie()
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folderPath)

        guard case .failed = cleanup else {
            Issue.record("Expected a failure, got \(cleanup)")
            return
        }
        #expect(try String(contentsOf: workingFolder.movieURL, encoding: .utf8) == "movie")
    }

    /// Many external and network drives have no way to rename a file without
    /// possibly replacing another.
    @Test(.timeLimit(.minutes(1)))
    func aDriveWithoutExclusiveRenamingKeepsBothFiles() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        try await withExFATVolume(in: testEnvironment.rootURL) { volumeURL in
            let values = try volumeURL.resourceValues(forKeys: [.volumeSupportsExclusiveRenamingKey])
            #expect(values.volumeSupportsExclusiveRenaming == false)

            let outputURL = volumeURL.appendingPathComponent("Movie.m4v")
            let first = try makeWorkingFolder(for: outputURL, movie: "first movie")
            #expect(first.moveMovie(to: outputURL) == .moved(outputURL))

            let second = try makeWorkingFolder(for: outputURL, movie: "second movie")
            let numberedURL = volumeURL.appendingPathComponent("Movie 2.m4v")
            #expect(second.moveMovie(to: outputURL) == .moved(numberedURL))

            #expect(try String(contentsOf: outputURL, encoding: .utf8) == "first movie")
            #expect(try String(contentsOf: numberedURL, encoding: .utf8) == "second movie")
            let names = try fileManager.contentsOfDirectory(atPath: volumeURL.path)
            #expect(names.filter { !$0.hasPrefix(".") }.sorted() == ["Movie 2.m4v", "Movie.m4v"])
        }
    }

    private func addFile(besideMovieIn workingFolder: RipWorkingFolder) throws -> URL {
        let url = workingFolder.movieURL.deletingLastPathComponent().appendingPathComponent("Notes.txt")
        try "someone's file".write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func makeWorkingFolder(for outputURL: URL, movie: String?) throws -> RipWorkingFolder {
        let workingFolder = try RipWorkingFolder(
            creatingFolderFor: RipWorkingFolder.movieURL(for: outputURL),
            fileManager: fileManager
        )
        try movie?.write(to: workingFolder.movieURL, atomically: true, encoding: .utf8)
        return workingFolder
    }

    private func withExFATVolume(in directoryURL: URL, _ body: (URL) throws -> Void) async throws {
        let imageURL = directoryURL.appendingPathComponent("Drive.dmg")
        let volumeURL = directoryURL.appendingPathComponent("Drive", isDirectory: true)
        try fileManager.createDirectory(at: volumeURL, withIntermediateDirectories: false)

        try await runDiskImageTool("create", "-size", "32m", "-fs", "ExFAT", "-volname", "Drive", imageURL.path)
        try await runDiskImageTool("attach", "-nobrowse", "-mountpoint", volumeURL.path, imageURL.path)
        let result = Result { try body(volumeURL) }
        try await runDiskImageTool("detach", "-force", volumeURL.path)
        try result.get()
    }

    private func runDiskImageTool(_ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice

        let status: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
        try #require(status == 0, "hdiutil \(arguments.joined(separator: " ")) failed")
    }
}
