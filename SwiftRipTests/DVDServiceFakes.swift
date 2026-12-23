//
//  DVDServiceFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipTestSupport {
    struct NoOpDVDDeviceEjector: DVDDeviceEjecting {
        func ejectDVD(at url: URL) throws {}
    }

    struct ThrowingDVDDeviceEjector: DVDDeviceEjecting {
        let errorDescription: String

        func ejectDVD(at url: URL) throws {
            throw NSError(
                domain: "SwiftRipTests.ThrowingDVDDeviceEjector",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: errorDescription]
            )
        }
    }

    @MainActor
    final class RecordingDVDDeviceEjector: DVDDeviceEjecting {
        private(set) var ejectedURLs: [URL] = []

        func ejectDVD(at url: URL) throws {
            ejectedURLs.append(url)
        }
    }
}
