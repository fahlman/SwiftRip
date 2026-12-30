import Foundation

/// SwiftRip ships a copy of Sparkle's license. A pull request from Dependabot moves
/// SwiftRip to a newer Sparkle but leaves that copy alone, so the fast check compares them.
enum SparkleLicense {
    static func check(
        _ copy: URL,
        for pin: PackageResolved.Pin,
        download: (URL) async throws -> Data = { try await SwiftRipScriptsCore.download($0) }
    ) async throws {
        let source = URL(string: "https://raw.githubusercontent.com/sparkle-project/Sparkle/\(pin.revision)/LICENSE")!
        let official: Data
        do {
            official = try await download(source)
        } catch {
            throw ScriptFailure("ERROR: Could not download the license of Sparkle \(pin.version) to compare it: \(error)")
        }
        if try Data(contentsOf: copy) != official {
            throw ScriptFailure("ERROR: \(copy.lastPathComponent) isn't the license of Sparkle \(pin.version). Replace it with \(source.absoluteString)")
        }
    }
}
