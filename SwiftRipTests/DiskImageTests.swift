//
//  DiskImageTests.swift
//  SwiftRipTests
//

import Foundation
import Testing

/// The screen tests take disks out, by force if they must. That they only ever take out
/// their own is checked here, with a stand-in for hdiutil, so nothing is connected.
@MainActor
struct DiskImageTests {
    @Test func aNameThatIsTakenLeavesTheOtherDiskAlone() throws {
        try withDisks { disks, folder in
            disks.insert("/Someone/Else.dmg")
            let image = try makeImage(in: folder, on: disks)

            try image.connect()
            #expect(try image.volume.path == "/Volumes/DISC 1")
            #expect(try image.isConnected)

            try image.cleanUp()
            #expect(disks.detached == [["/dev/disk5", "-force"]])
            #expect(disks.connected.map(\.file) == ["/Someone/Else.dmg"])
        }
    }

    /// SwiftRip ejects the disc, and then somebody connects another. macOS gives that one the
    /// same name and the same device.
    @Test(arguments: ["/Someone/Else.dmg", "/Someone/image.dmg"])
    func aDiskThatTookItsPlaceIsLeftAlone(_ otherFile: String) throws {
        try withDisks { disks, folder in
            let image = try makeImage(in: folder, on: disks)
            try image.connect()
            let itsPlace = try #require(disks.connected.first)
            disks.connected = []
            disks.insert(otherFile)
            let other = try #require(disks.connected.first)
            #expect(other.device == itsPlace.device)
            #expect(other.mountPoint == itsPlace.mountPoint)

            #expect(try !image.isConnected)
            #expect(throws: DiskImageFailure.self) { try image.disconnect(isUnplugged: true) }
            try image.cleanUp()

            #expect(disks.detached.isEmpty)
            #expect(disks.connected.map(\.file) == [otherFile])
        }
    }

    /// Without its file, macOS would be left with a broken disk.
    @Test func aDiskThatStaysInKeepsItsFile() throws {
        try withDisks { disks, folder in
            let image = try makeImage(in: folder, on: disks)
            let file = image.file
            try image.connect()
            disks.refusesToDetach = true

            #expect(throws: ToolFailure.self) { try image.disconnect() }
            #expect(throws: ToolFailure.self) { try image.cleanUp() }

            #expect(image.file == file)
            #expect(FileManager.default.fileExists(atPath: file.path))
            #expect(try image.isConnected)
            #expect(try DiskImage.connectedFiles(in: folder, hdiutil: disks.hdiutil) == [file.path])
        }
    }

    @Test func aDiskCanComeBackInAnotherPlace() throws {
        try withDisks { disks, folder in
            let image = try makeImage(in: folder, on: disks)
            let firstFile = image.file
            try image.connect()
            #expect(try image.volume.path == "/Volumes/DISC")

            try image.disconnect()
            #expect(disks.detached == [["/dev/disk4"]])
            #expect(try !image.isConnected)
            #expect(image.file != firstFile)
            #expect(!FileManager.default.fileExists(atPath: firstFile.path))

            disks.insert("/Someone/Else.dmg")
            try image.connect()
            #expect(try image.volume.path == "/Volumes/DISC 1")
            #expect(try image.isConnected)

            try image.cleanUp()
            #expect(disks.detached.last == ["/dev/disk5", "-force"])
            #expect(disks.connected.map(\.file) == ["/Someone/Else.dmg"])
            #expect(try DiskImage.connectedFiles(in: folder, hdiutil: disks.hdiutil) == [])
        }
    }

    /// Even then it has to be taken out again.
    @Test func aDiskWithoutAVolumeIsStillTakenOut() throws {
        try withDisks { disks, folder in
            let image = try makeImage(in: folder, on: disks)
            disks.mountsVolumes = false

            #expect(throws: DiskImageFailure.self) { try image.connect() }
            #expect(disks.connected.count == 1)

            try image.cleanUp()
            #expect(disks.connected.isEmpty)
        }
    }

    private func makeImage(in folder: URL, on disks: StandInDisks) throws -> DiskImage {
        let file = folder.appending(path: "image.dmg")
        try Data("A disk".utf8).write(to: file)
        return DiskImage(file: file, hdiutil: disks.hdiutil)
    }

    private func withDisks(_ check: (StandInDisks, URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(StandInDisks(), folder)
    }
}

/// Connects and lists disks the way hdiutil does, in memory only. Every volume wants the
/// name DISC, and each disk gets the lowest device and name that are free.
@MainActor
private final class StandInDisks {
    struct Disk {
        let file: String
        let device: String
        let mountPoint: String?
    }

    var connected: [Disk] = []
    var refusesToDetach = false
    var mountsVolumes = true
    private(set) var detached: [[String]] = []

    func insert(_ file: String) {
        var device = 4
        while connected.contains(where: { $0.device == "/dev/disk\(device)" }) {
            device += 1
        }
        var mountPoint = "/Volumes/DISC"
        var number = 0
        while connected.contains(where: { $0.mountPoint == mountPoint }) {
            number += 1
            mountPoint = "/Volumes/DISC \(number)"
        }
        connected.append(Disk(file: file, device: "/dev/disk\(device)", mountPoint: mountsVolumes ? mountPoint : nil))
    }

    func hdiutil(_ arguments: [String]) throws -> Data {
        switch arguments.first {
        case "attach":
            insert(arguments.last ?? "")
            return try answer(["system-entities": connected.suffix(1).flatMap { entities(of: $0) }])
        case "info":
            let images = connected.map { disk -> [String: Any] in
                ["image-path": disk.file, "system-entities": entities(of: disk)]
            }
            return try answer(["images": images])
        case "detach" where !refusesToDetach:
            detached.append(Array(arguments.dropFirst()))
            connected.removeAll { $0.device == arguments[1] }
            return Data()
        default:
            throw ToolFailure(command: "hdiutil", status: 1)
        }
    }

    /// The volume is on a part of the disk, as it is on a real one.
    private func entities(of disk: Disk) -> [[String: String]] {
        var part = ["dev-entry": "\(disk.device)s1"]
        part["mount-point"] = disk.mountPoint
        return [["dev-entry": disk.device], part]
    }

    private func answer(_ properties: [String: Any]) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0)
    }
}
