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
    /// Whether it's a disc or a disc image. A folder can't be ejected: that would take
    /// out the whole drive it's on.
    nonisolated let isEjectable: Bool

    nonisolated var path: String {
        url.path
    }

    nonisolated init(id: String, name: String, path: String, isEjectable: Bool = false) {
        self.init(
            id: id,
            name: name,
            url: URL(fileURLWithPath: path, isDirectory: true),
            isEjectable: isEjectable
        )
    }

    nonisolated init(id: String? = nil, name: String? = nil, url: URL, isEjectable: Bool = false) {
        self.url = url
        self.id = id ?? url.path
        self.name = name ?? url.lastPathComponent
        self.isEjectable = isEjectable
    }

    /// The DVD at an address, or nil if there's none.
    nonisolated static func find(at url: URL, using fileManager: FileManager) -> DVDVolume? {
        let isVolume = try? url.resourceValues(forKeys: [.isVolumeKey]).isVolume
        let dvd = DVDVolume(url: url, isEjectable: isVolume ?? false)
        return dvd.isAvailable(using: fileManager) ? dvd : nil
    }

    /// Whether there's a movie to read. A sleeping drive can take seconds to answer.
    nonisolated func isAvailable(using fileManager: FileManager) -> Bool {
        let videoTSURL = url.appendingPathComponent(Self.videoTSDirectoryName, isDirectory: true)
        var isDirectory: ObjCBool = false

        return fileManager.fileExists(atPath: videoTSURL.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}

extension URL {
    /// A DVD can be a whole disc, or a folder on a drive.
    nonisolated func isOnVolume(at volumeURL: URL) -> Bool {
        pathComponents.starts(with: volumeURL.pathComponents)
    }
}
