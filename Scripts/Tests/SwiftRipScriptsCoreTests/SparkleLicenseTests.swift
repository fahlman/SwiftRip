import Foundation
import Testing
@testable import SwiftRipScriptsCore

struct SparkleLicenseTests {
    private func check(copy: String, official: String) async throws {
        let folder = try TemporaryDirectory(prefix: "license")
        let file = folder.url.appending(path: "Sparkle_LICENSE")
        try file.writeText(copy)
        try await SparkleLicense.check(file, for: .init(revision: "abc123", version: "2.12.0")) { source in
            #expect(source.pathComponents.contains("abc123"))
            return Data(official.utf8)
        }
        withExtendedLifetime(folder) {}
    }

    @Test func acceptsThePinnedVersionsLicense() async throws {
        try await check(copy: "The license\n", official: "The license\n")
    }

    @Test func refusesAnotherVersionsLicense() async {
        await #expect(throws: ScriptFailure.self) {
            try await check(copy: "The license\n", official: "The license, with a new notice\n")
        }
    }
}
