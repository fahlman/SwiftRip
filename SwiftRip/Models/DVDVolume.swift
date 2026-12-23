//
//  DVDVolume.swift
//  SwiftRip
//

import Foundation

struct DVDVolume: Identifiable, Hashable, Sendable {
    nonisolated static let videoTSDirectoryName = "VIDEO_TS"

    nonisolated let id: String
    nonisolated let name: String
    nonisolated let url: URL

    nonisolated var path: String {
        url.path
    }

    nonisolated init(id: String, name: String, path: String) {
        self.init(id: id, name: name, url: URL(fileURLWithPath: path, isDirectory: true))
    }

    nonisolated init(id: String? = nil, name: String? = nil, url: URL) {
        self.url = url
        self.id = id ?? url.path
        self.name = name ?? url.lastPathComponent
    }

    /// Whether there's a movie to read. A sleeping drive can take seconds to answer.
    nonisolated func isAvailable(using fileManager: FileManager) -> Bool {
        let videoTSURL = url.appendingPathComponent(Self.videoTSDirectoryName, isDirectory: true)
        var isDirectory: ObjCBool = false

        return fileManager.fileExists(atPath: videoTSURL.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// A DVD can be a whole disc, or a folder on a drive.
    nonisolated func isOnVolume(at volumeURL: URL) -> Bool {
        url.pathComponents.starts(with: volumeURL.pathComponents)
    }
}
