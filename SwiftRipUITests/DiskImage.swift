//
//  DiskImage.swift
//  SwiftRipUITests
//

import Foundation

/// A disk image that stands in for a disc or an external drive. macOS treats it as one:
/// it's a volume of its own, which can be ejected, unplugged and connected again.
///
/// Everything on it is put there before it's connected. If a test read or wrote files on
/// it, macOS could ask the person at the Mac for permission first.
final class DiskImage {
    private let folder: URL
    private let name: String
    private var file: URL

    var volume: URL { URL(filePath: "/Volumes/\(name)", directoryHint: .isDirectory) }

    var isConnected: Bool {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []
        return volumes.contains { $0.path == volume.path }
    }

    /// Like a DVD, nothing can write to it.
    static func disc(holding contents: URL, in folder: URL) throws -> DiskImage {
        let image = DiskImage(in: folder, fileExtension: "iso")
        try hdiutil(["makehybrid", "-quiet", "-iso", "-joliet", "-default-volume-name", image.name, "-o", image.file.path, contents.path])
        try image.connect()
        return image
    }

    static func drive(megabytes: Int, holding contents: URL, in folder: URL) throws -> DiskImage {
        let image = DiskImage(in: folder, fileExtension: "dmg")
        try hdiutil([
            "create", "-quiet", "-size", "\(megabytes)m", "-fs", "HFS+", "-format", "UDRW",
            "-volname", image.name, "-srcfolder", contents.path, image.file.path
        ])
        try image.connect()
        return image
    }

    private init(in folder: URL, fileExtension: String) {
        self.folder = folder
        name = "SWIFTRIP\(UUID().uuidString.prefix(6))"
        file = folder.appending(path: "\(name).\(fileExtension)")
    }

    func connect() throws {
        try Self.hdiutil(["attach", "-quiet", "-noautoopen", file.path])
    }

    /// `isUnplugged` takes it out even if it's in use, with no warning to whoever uses it.
    func disconnect(isUnplugged: Bool = false) throws {
        try Self.hdiutil(["detach", "-quiet", volume.path] + (isUnplugged ? ["-force"] : []))
        // macOS remembers which file a volume came from, even if it's renamed, and could
        // connect it again by itself. It doesn't know a copy.
        let copy = folder.appending(path: "\(UUID().uuidString).\(file.pathExtension)")
        try FileManager.default.copyItem(at: file, to: copy)
        try FileManager.default.removeItem(at: file)
        file = copy
    }

    /// Starts a program that keeps it in use until it's terminated or let go of.
    func startUsing() throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/cat")
        process.currentDirectoryURL = volume
        process.standardInput = Pipe()
        try process.run()
        return process
    }

    private static func hdiutil(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hdiutil")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw DiskImageFailure(command: arguments[0], status: process.terminationStatus)
        }
    }
}

struct DiskImageFailure: Error, CustomStringConvertible {
    let command: String
    let status: Int32

    var description: String { "hdiutil \(command) failed with status \(status)." }
}
