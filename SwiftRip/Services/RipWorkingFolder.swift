//
//  RipWorkingFolder.swift
//  SwiftRip
//

import Darwin
import Foundation

/// Where a rip's movie is once HandBrake has ended by itself.
nonisolated enum RipPlacement: Equatable, Sendable {
    case moved(URL)
    /// It should still be in the working folder. The message says so to the user.
    case notMoved(URL, message: String)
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

/// What became of the incomplete movie when a rip was stopped.
nonisolated enum RipCleanup: Equatable, Sendable {
    case noMovie
    case deletedMovie(URL)
    /// It should still be in the working folder. The message says so to the user.
    case notDeleted(URL, message: String)
}

/// A folder that one rip makes for itself, beside where its movie will go.
///
/// Another app can put a file at the movie's own name at any time during a rip,
/// so HandBrake writes only in here. A value exists only once this rip has
/// created the folder, which fails if anything has that name.
///
/// This is the only code that moves or deletes a rip's files. People can see the
/// folder and put other files in it, so it only ever touches the movie, and the
/// folder goes only if it's empty. Anything it can't be sure of stays where it is
/// and is reported.
nonisolated struct RipWorkingFolder {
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

    /// False if there's no movie, or if its size can't be read.
    var hasEmptyMovie: Bool {
        (try? movieURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == 0
    }

    /// Moves the movie to `outputURL`, or to the next free name if that one is taken.
    func moveMovie(to outputURL: URL) -> RipPlacement {
        do {
            guard try hasMovie() else { return .noMovie }

            for candidateURL in OutputURLResolver(fileManager: fileManager).candidateURLs(for: outputURL) {
                if try renameMovie(to: candidateURL) {
                    return .moved(candidateURL)
                }
            }
            throw POSIXError(.EEXIST)
        } catch {
            return .notMoved(movieURL, message: AppStrings.movieNotMoved(
                path: movieURL.path,
                errorDescription: error.localizedDescription
            ))
        }
    }

    /// Deletes the incomplete movie of a rip that was stopped.
    func deleteMovie() -> RipCleanup {
        do {
            guard try hasMovie() else { return .noMovie }
            guard unlink(movieURL.path) == 0 else { throw Self.lastError }
            return .deletedMovie(movieURL)
        } catch {
            return .notDeleted(movieURL, message: AppStrings.incompleteMovieNotDeleted(
                path: movieURL.path,
                errorDescription: error.localizedDescription
            ))
        }
    }

    /// Returns why the folder is still there, if it is.
    func removeIfEmpty() -> String? {
        if rmdir(folderURL.path) == 0 || errno == ENOENT {
            return nil
        }
        return AppStrings.workingFolderNotRemoved(
            path: folderURL.path,
            errorDescription: Self.lastError.localizedDescription
        )
    }

    /// False only if the folder is there and the movie isn't. When the folder can't
    /// be found either, its drive may be unplugged or someone may have moved it, so
    /// the movie could still exist.
    private func hasMovie() throws -> Bool {
        do {
            let attributes = try fileManager.attributesOfItem(atPath: movieURL.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw POSIXError(.EFTYPE) }
            return true
        } catch CocoaError.fileReadNoSuchFile {
            _ = try fileManager.attributesOfItem(atPath: folderURL.path)
            return false
        }
    }

    /// Returns false if the name is taken.
    private func renameMovie(to url: URL) throws -> Bool {
        if renamex_np(movieURL.path, url.path, UInt32(RENAME_EXCL)) == 0 {
            return true
        }

        // FAT and network drives can't refuse to replace a file as they rename one,
        // but they can refuse to create one. Creating an empty file takes the name
        // for this rip, and the movie then replaces that file. Anything another app
        // writes to the empty file in between is lost, and if the movie can't
        // replace it, it stays, since by then it might not be this rip's.
        if errno == ENOTSUP {
            let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
            if descriptor >= 0 {
                close(descriptor)
                guard rename(movieURL.path, url.path) == 0 else { throw Self.lastError }
                return true
            }
        }

        guard errno == EEXIST else { throw Self.lastError }
        return false
    }

    private static var lastError: POSIXError {
        POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
}
