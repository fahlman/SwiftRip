//
//  RipWorkingFile.swift
//  SwiftRip
//

import Darwin
import Foundation

/// The file HandBrake writes during a rip.
///
/// Nothing reserves the movie's own name while HandBrake scans the disc and
/// encodes, so another app can put a file there. This name belongs to one rip
/// alone, so a file found under it is that rip's to move or delete.
struct RipWorkingFile: Sendable {
    private static let maximumMoveAttempts = 10

    let url: URL

    /// The file goes in the movie's folder, so moving it is only a rename.
    init(for outputURL: URL) {
        url = outputURL
            .deletingLastPathComponent()
            .appendingPathComponent("SwiftRip-\(UUID().uuidString)")
            .appendingPathExtension(outputURL.pathExtension)
    }

    /// Gives the file the movie's name, or the next free one if another app has
    /// taken it, and never replaces a file. Returns where the file is, which is
    /// still here if it couldn't be moved, or nil if HandBrake didn't make one.
    func moveIntoPlace(at outputURL: URL, fileManager: FileManager) -> URL? {
        guard isRegularFile(fileManager: fileManager) else { return nil }

        let outputURLResolver = OutputURLResolver(fileManager: fileManager)
        for _ in 1...Self.maximumMoveAttempts {
            let availableURL = outputURLResolver.availableURL(for: outputURL)
            if renamex_np(url.path, availableURL.path, UInt32(RENAME_EXCL)) == 0 {
                return availableURL
            }
            if errno == EEXIST {
                continue
            }
            // Some file systems can't refuse to replace a file as they rename.
            // FileManager won't replace one either, but it has to look first.
            if (try? fileManager.moveItem(at: url, to: availableURL)) != nil {
                return availableURL
            }
        }

        return url
    }

    /// Deletes the file, and returns whether there was one.
    func delete(fileManager: FileManager) throws -> Bool {
        guard isRegularFile(fileManager: fileManager) else { return false }

        try fileManager.removeItem(at: url)
        return true
    }

    private func isRegularFile(fileManager: FileManager) -> Bool {
        let attributes = try? fileManager.attributesOfItem(atPath: url.path)
        return attributes?[.type] as? FileAttributeType == .typeRegular
    }
}
