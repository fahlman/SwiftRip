//
//  DVDAccess.swift
//  SwiftRip
//

import AppKit
import Foundation

protocol DVDDeviceEjecting: Sendable {
    @MainActor func ejectDVD(at url: URL) throws
}

struct WorkspaceDVDDeviceEjector: DVDDeviceEjecting {
    func ejectDVD(at url: URL) throws {
        try NSWorkspace.shared.unmountAndEjectDevice(at: url)
    }
}

typealias DVDInputAccess = SecurityScopedResourceAccess

@MainActor
protocol DVDInputAccessProviding {
    func startAccessingDVD(at url: URL) -> any DVDInputAccess
}

@MainActor
final class SecurityScopedDVDInputAccessProvider: DVDInputAccessProviding {
    private let accessProvider: any SecurityScopedResourceAccessProviding

    init(accessProvider: any SecurityScopedResourceAccessProviding = DefaultSecurityScopedResourceAccessProvider()) {
        self.accessProvider = accessProvider
    }

    func startAccessingDVD(at url: URL) -> any DVDInputAccess {
        accessProvider.startAccessing(url)
    }
}
