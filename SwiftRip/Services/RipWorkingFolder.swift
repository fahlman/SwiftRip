//
//  RipWorkingFolder.swift
//  SwiftRip
//

import Darwin
import Foundation

/// What became of an incomplete movie when its rip was stopped.
enum RipCleanup: Sendable {
    case nothingToDelete
    case deletedMovie(URL)
    case failed(errorDescription: String)
}

/// A folder that one rip makes for itself, beside where its movie will go.
///
/// Another app can put a file at the movie's own name at any time during a rip,
/// so HandBrake writes only in here. A value exists only once this rip has
/// created the folder, which fails if anything has that name. So what's inside is
/// this rip's, and nothing outside is ever deleted or replaced.
struct RipWorkingFolder {
    private static let maximumMoveAttempts = 10

    let movieURL: URL
    private let folderURL: URL
    private let fileManager: FileManager

    /// A place for HandBrake to write the movie, in a folder that doesn't exist yet.
    static func movieURL(for outputURL: URL) -> URL {
        outputURL
            .deletingLastPathComponent()
            .appendingPathComponent("\(RipConfiguration.appName)-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(outputURL.lastPathComponent)
    }

    init(creatingFolderFor movieURL: URL, fileManager: FileManager) throws {
        self.movieURL = movieURL
        self.folderURL = movieURL.deletingLastPathComponent()
        self.fileManager = fileManager
        try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: false)
    }

    /// Moves the movie to `outputURL`, or to the next free name if that one is
    /// taken, and removes the folder. Returns where the movie is, which is still
    /// in here if it couldn't be moved, or nil if HandBrake didn't make one.
    func moveMovie(to outputURL: URL) -> URL? {
        guard hasMovie else {
            try? fileManager.removeItem(at: folderURL)
            return nil
        }

        let outputURLResolver = OutputURLResolver(fileManager: fileManager)
        for _ in 1...Self.maximumMoveAttempts {
            let availableURL = outputURLResolver.availableURL(for: outputURL)
            switch renameMovie(to: availableURL) {
            case 0:
                try? fileManager.removeItem(at: folderURL)
                return availableURL
            case EEXIST:
                continue
            default:
                return movieURL
            }
        }

        return movieURL
    }

    /// Deletes the folder and the incomplete movie in it.
    func delete() -> RipCleanup {
        let hadMovie = hasMovie
        do {
            try fileManager.removeItem(at: folderURL)
            return hadMovie ? .deletedMovie(movieURL) : .nothingToDelete
        } catch {
            return .failed(errorDescription: error.localizedDescription)
        }
    }

    /// For a rip that never launched HandBrake, so it has no file to delete.
    func deleteIfEmpty() {
        rmdir(folderURL.path)
    }

    private var hasMovie: Bool {
        let attributes = try? fileManager.attributesOfItem(atPath: movieURL.path)
        return attributes?[.type] as? FileAttributeType == .typeRegular
    }

    /// Returns 0, or the error number: `EEXIST` if the name is taken.
    private func renameMovie(to url: URL) -> Int32 {
        if renamex_np(movieURL.path, url.path, UInt32(RENAME_EXCL)) == 0 {
            return 0
        }
        guard errno == ENOTSUP else { return errno }

        // FAT and network drives can't refuse to replace a file as they rename one,
        // but they can refuse to create one. Creating an empty file takes the name
        // for this rip, and the movie then replaces that file.
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
        guard descriptor >= 0 else { return errno }
        close(descriptor)
        return rename(movieURL.path, url.path) == 0 ? 0 : errno
    }
}
