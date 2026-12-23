//
//  SecurityScopedAccessFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipTestSupport {
    @MainActor
    final class RecordingAccessProvider: SecurityScopedResourceAccessProviding {
        private(set) var accesses: [RecordingAccess] = []
        /// Folders can be found but not opened, as when the sandbox refuses.
        var deniesAccess = false

        func startAccessing(_ url: URL) -> any SecurityScopedResourceAccess {
            let access = RecordingAccess(url: url, isAccessing: !deniesAccess)
            accesses.append(access)
            return access
        }
    }

    @MainActor
    final class RecordingAccess: SecurityScopedResourceAccess {
        let url: URL
        private(set) var isAccessing: Bool
        private(set) var stopCount = 0

        init(url: URL, isAccessing: Bool) {
            self.url = url
            self.isAccessing = isAccessing
        }

        func stopAccessing() {
            stopCount += 1
            isAccessing = false
        }
    }
}
