//
//  RipWorkingFileTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipWorkingFileTests {

    @Test func everyRipHasItsOwnNameInTheMoviesFolder() {
        let outputURL = URL(fileURLWithPath: "/tmp/Movies/Movie.m4v")
        let first = RipWorkingFile(for: outputURL).url
        let second = RipWorkingFile(for: outputURL).url

        #expect(first != second)
        #expect(first.deletingLastPathComponent().path == "/tmp/Movies")
        #expect(first.pathExtension == "m4v")
    }

    /// A broken link looks like a free name, but moving a file there would replace it.
    @Test func aFileThatCannotBeMovedIsKeptWhereItIs() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = FileManager.default
        try fileManager.createSymbolicLink(
            at: testEnvironment.outputURL,
            withDestinationURL: testEnvironment.rootURL.appendingPathComponent("Missing.m4v")
        )
        let workingFile = RipWorkingFile(for: testEnvironment.outputURL)
        try "movie".write(to: workingFile.url, atomically: true, encoding: .utf8)

        #expect(workingFile.moveIntoPlace(at: testEnvironment.outputURL, fileManager: fileManager) == workingFile.url)
        #expect(try String(contentsOf: workingFile.url, encoding: .utf8) == "movie")
        #expect(try fileManager.destinationOfSymbolicLink(atPath: testEnvironment.outputURL.path).hasSuffix("Missing.m4v"))
    }

    @Test func onlyAFileIsMovedOrDeleted() throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = FileManager.default
        let workingFile = RipWorkingFile(for: testEnvironment.outputURL)
        #expect(workingFile.moveIntoPlace(at: testEnvironment.outputURL, fileManager: fileManager) == nil)
        #expect(try !workingFile.delete(fileManager: fileManager))

        try fileManager.createDirectory(at: workingFile.url, withIntermediateDirectories: false)
        #expect(workingFile.moveIntoPlace(at: testEnvironment.outputURL, fileManager: fileManager) == nil)
        #expect(try !workingFile.delete(fileManager: fileManager))
        #expect(fileManager.fileExists(atPath: workingFile.url.path))
    }
}
