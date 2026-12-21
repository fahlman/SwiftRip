//
//  RipWorkingFolder.swift
//  SwiftRip
//

import Darwin
import Foundation

/// Where a rip's movie is once HandBrake has ended by itself.
enum RipPlacement: Equatable, Sendable {
    case moved(URL)
    /// Still in the working folder, because it couldn't be moved.
    case notMoved(URL, errorDescription: String)
    case noMovie

    var movieURL: URL? {
        switch self {
        case .moved(let url), .notMoved(let url, _):
            return url
        case .noMovie:
            return nil
        }
    }
}

/// What became of an incomplete movie when its rip was stopped.
enum RipCleanup: Equatable, Sendable {
    case noMovie
    case deletedMovie(URL)
    /// The movie is still there.
    case failed(errorDescription: String)
}

/// A folder that one rip makes for itself, beside where its movie will go.
///
/// Another app can put a file at the movie's own name at any time during a rip,
/// so HandBrake writes only in here. A value exists only once this rip has
/// created the folder, which fails if anything has that name.
///
/// People can see the folder and put other files in it, so only the movie is ever
/// moved or deleted, and the folder goes only once it's empty. Each step acts on
/// the movie and goes by the result. Looking first and acting on what was found
/// could mistake a failed look for a missing movie.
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

    /// Moves the movie to `outputURL`, or to the next free name if that one is taken.
    func moveMovie(to outputURL: URL) -> RipPlacement {
        let outputURLResolver = OutputURLResolver(fileManager: fileManager)
        var errorCode = EEXIST

        for _ in 1...Self.maximumMoveAttempts where errorCode == EEXIST {
            let availableURL = outputURLResolver.availableURL(for: outputURL)
            errorCode = renameMovie(to: availableURL)
            if errorCode == 0 {
                deleteIfEmpty()
                return .moved(availableURL)
            }
        }

        if errorCode == ENOENT {
            deleteIfEmpty()
            return .noMovie
        }
        return .notMoved(movieURL, errorDescription: Self.description(of: errorCode))
    }

    /// Deletes the incomplete movie of a rip that was stopped.
    func deleteMovie() -> RipCleanup {
        if unlink(movieURL.path) == 0 {
            deleteIfEmpty()
            return .deletedMovie(movieURL)
        }

        let errorCode = errno
        if errorCode == ENOENT {
            deleteIfEmpty()
            return .noMovie
        }
        return .failed(errorDescription: Self.description(of: errorCode))
    }

    func deleteIfEmpty() {
        rmdir(folderURL.path)
    }

    /// Returns 0 or an error number: `EEXIST` if the name is taken, and `ENOENT` if
    /// there's no movie.
    private func renameMovie(to url: URL) -> Int32 {
        if renamex_np(movieURL.path, url.path, UInt32(RENAME_EXCL)) == 0 {
            return 0
        }
        guard errno == ENOTSUP else { return errno }

        // FAT and network drives can't refuse to replace a file as they rename one,
        // but they can refuse to create one. Creating an empty file takes the name
        // for this rip, and the movie then replaces that file. Anything another app
        // writes to the empty file in between is lost, and if the movie can't
        // replace it, it stays, since by then it might not be this rip's.
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
        guard descriptor >= 0 else { return errno }
        close(descriptor)
        return rename(movieURL.path, url.path) == 0 ? 0 : errno
    }

    private static func description(of errorCode: Int32) -> String {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)).localizedDescription
    }
}
