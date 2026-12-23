//
//  DVDServiceFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipTestSupport {
    struct NoOpDVDDeviceEjector: DVDDeviceEjecting {
        func ejectDVD(at url: URL) async throws {}
    }

    struct ThrowingDVDDeviceEjector: DVDDeviceEjecting {
        let errorDescription: String

        func ejectDVD(at url: URL) async throws {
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

        func ejectDVD(at url: URL) async throws {
            ejectedURLs.append(url)
        }
    }

    /// Stands in for a drive that takes its time. It fails the first eject once
    /// `finishEjecting()` is called, and does the next one at once.
    @MainActor
    final class SlowDVDDeviceEjector: DVDDeviceEjecting {
        private(set) var ejectCount = 0
        private let ejectGate = AsyncStream<Void>.makeStream()

        func finishEjecting() {
            ejectGate.continuation.finish()
        }

        func ejectDVD(at url: URL) async throws {
            ejectCount += 1
            guard ejectCount == 1 else { return }

            for await _ in ejectGate.stream {}
            throw CocoaError(.fileReadUnknown)
        }
    }
}
