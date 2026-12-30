//
//  DiskImage.swift
//  SwiftRipUITests
//

import Foundation

/// A disk image that stands in for a disc or an external drive. macOS treats it as one:
/// it's a volume of its own, which can be ejected, unplugged and connected again.
///
/// Before it takes anything out, it asks macOS which device this very file is connected as.
/// A name in `/Volumes` or a device number isn't enough: somebody else's disk can have the
/// name already, or get either one as soon as this image is gone.
///
/// Everything on it is put there before it's connected. If a test read or wrote files on
/// it, macOS could ask the person at the Mac for permission first.
///
/// The unit tests compile this file too, so they can check it without connecting anything.
@MainActor
final class DiskImage {
    /// Runs hdiutil with these arguments, and returns what it printed.
    typealias Hdiutil = @MainActor ([String]) throws -> Data

    private(set) var file: URL
    private let hdiutil: Hdiutil
    private var lastVolume: URL?
    private var otherProgram: Process?

    /// Like a DVD, nothing can write to it.
    static func disc(holding contents: URL, in folder: URL) throws -> DiskImage {
        let name = uniqueName()
        let file = folder.appending(path: "\(name).iso")
        _ = try runHdiutil(["makehybrid", "-quiet", "-iso", "-joliet", "-default-volume-name", name, "-o", file.path, contents.path])
        return DiskImage(file: file)
    }

    static func drive(megabytes: Int, holding contents: URL, in folder: URL) throws -> DiskImage {
        let name = uniqueName()
        let file = folder.appending(path: "\(name).dmg")
        _ = try runHdiutil([
            "create", "-quiet", "-size", "\(megabytes)m", "-fs", "HFS+", "-format", "UDRW",
            "-volname", name, "-srcfolder", contents.path, file.path
        ])
        return DiskImage(file: file)
    }

    private static func uniqueName() -> String {
        "SWIFTRIP\(UUID().uuidString.prefix(6))"
    }

    /// An image that isn't connected yet.
    init(file: URL, hdiutil: @escaping Hdiutil = DiskImage.runHdiutil) {
        self.file = file
        self.hdiutil = hdiutil
    }

    /// Where macOS put it when it was last connected. That's its name in `/Volumes`, or that
    /// name with a number if there was a volume with it already.
    var volume: URL {
        get throws {
            guard let lastVolume else { throw DiskImageFailure("\(file.lastPathComponent) was never connected.") }
            return lastVolume
        }
    }

    var isConnected: Bool {
        get throws {
            guard let lastVolume, let connection = try currentConnection() else { return false }
            return connection.entities.contains { $0.mountPoint == lastVolume.path }
        }
    }

    func connect() throws {
        let connection = try PropertyListDecoder().decode(
            Connection.self,
            from: hdiutil(["attach", "-plist", "-noautoopen", file.path])
        )
        guard let mountPoint = connection.entities.compactMap(\.mountPoint).first else {
            throw DiskImageFailure("\(file.lastPathComponent) was connected, but has no volume.")
        }
        lastVolume = URL(filePath: mountPoint, directoryHint: .isDirectory)
    }

    /// `isUnplugged` takes it out even if it's in use, with no warning to whoever uses it.
    func disconnect(isUnplugged: Bool = false) throws {
        guard let connection = try currentConnection() else {
            throw DiskImageFailure("\(file.lastPathComponent) isn't connected.")
        }
        try takeOut(connection, evenIfInUse: isUnplugged)
        // macOS remembers which file a volume came from, even if it's renamed, and could
        // connect it again by itself. It doesn't know a copy.
        let copy = file.deletingLastPathComponent().appending(path: "\(UUID().uuidString).\(file.pathExtension)")
        try FileManager.default.copyItem(at: file, to: copy)
        try FileManager.default.removeItem(at: file)
        file = copy
    }

    /// For the end of a test, however it ended: lets go of it, and takes it out if it's still in.
    func cleanUp() throws {
        stopUsing()
        if let connection = try currentConnection() {
            try takeOut(connection, evenIfInUse: true)
        }
    }

    /// Starts another program that keeps it in use until `stopUsing` or `cleanUp`.
    func startUsing() throws {
        let program = Process()
        program.executableURL = URL(filePath: "/bin/cat")
        program.currentDirectoryURL = try volume
        // It waits for something to read, which never comes.
        program.standardInput = Pipe()
        otherProgram = program
        try program.run()
    }

    func stopUsing() {
        guard let otherProgram, otherProgram.isRunning else { return }
        otherProgram.terminate()
        otherProgram.waitUntilExit()
    }

    /// The images in this folder that are connected now. Each still needs its file.
    static func connectedFiles(in folder: URL, hdiutil: Hdiutil = DiskImage.runHdiutil) throws -> [String] {
        // The names of the test folders are unique, wherever macOS says they are.
        try connections(hdiutil).compactMap(\.file).filter { $0.contains("/\(folder.lastPathComponent)/") }
    }

    /// How this image is connected now, or nil if it isn't.
    private func currentConnection() throws -> Connection? {
        try Self.connections(hdiutil).first { connection in
            // Only a file with the same name is looked at, because others can be on a drive
            // that takes long to answer.
            guard let path = connection.file, URL(filePath: path).lastPathComponent == file.lastPathComponent else { return false }
            return Self.realPath(path) == Self.realPath(file.path)
        }
    }

    private func takeOut(_ connection: Connection, evenIfInUse isForced: Bool) throws {
        guard let device = connection.device else {
            throw DiskImageFailure("\(file.lastPathComponent) is connected, but has no device.")
        }
        _ = try hdiutil(["detach", device] + (isForced ? ["-force"] : []))
    }

    private static func connections(_ hdiutil: Hdiutil) throws -> [Connection] {
        struct Info: Decodable {
            let images: [Connection]
        }
        return try PropertyListDecoder().decode(Info.self, from: hdiutil(["info", "-plist"])).images
    }

    /// The same for each way to write a path, such as `/var` and `/private/var`.
    private static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    static func runHdiutil(_ arguments: [String]) throws -> Data {
        try runTool("/usr/bin/hdiutil", arguments)
    }
}

/// One connected image, as `hdiutil info` lists it and `hdiutil attach` answers.
private struct Connection: Decodable {
    /// The disk itself, or one of its parts.
    struct Entity: Decodable {
        let device: String
        let mountPoint: String?

        private enum CodingKeys: String, CodingKey {
            case device = "dev-entry"
            case mountPoint = "mount-point"
        }
    }

    /// Only `hdiutil info` says this.
    let file: String?
    let entities: [Entity]

    /// The whole disk, such as `/dev/disk4`. Its parts have longer names, such as `/dev/disk4s1`.
    var device: String? {
        entities.map(\.device).min { $0.count < $1.count }
    }

    private enum CodingKeys: String, CodingKey {
        case file = "image-path"
        case entities = "system-entities"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        file = try container.decodeIfPresent(String.self, forKey: .file)
        entities = try container.decodeIfPresent([Entity].self, forKey: .entities) ?? []
    }
}

struct DiskImageFailure: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

/// Runs one of macOS's own tools and returns what it printed. Fails if the tool does.
func runTool(_ path: String, _ arguments: [String]) throws -> Data {
    let process = Process()
    process.executableURL = URL(filePath: path)
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    try process.run()
    let printed = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        let command = [URL(filePath: path).lastPathComponent] + arguments.prefix(1)
        throw ToolFailure(command: command.joined(separator: " "), status: process.terminationStatus)
    }
    return printed
}

struct ToolFailure: Error, CustomStringConvertible {
    let command: String
    let status: Int32

    var description: String { "\(command) failed with status \(status)." }
}
