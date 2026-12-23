//
//  DVDDeviceEjector.swift
//  SwiftRip
//

import Foundation

/// A drive can take seconds to eject a disc, so this returns only once it has.
protocol DVDDeviceEjecting: Sendable {
    func ejectDVD(at url: URL) async throws
}

struct SystemDVDDeviceEjector: DVDDeviceEjecting {
    func ejectDVD(at url: URL) async throws {
        try await FileManager.default.unmountVolume(at: url, options: [.allPartitionsAndEjectDisk, .withoutUI])
    }
}
