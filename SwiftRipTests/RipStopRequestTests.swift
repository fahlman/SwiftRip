//
//  RipStopRequestTests.swift
//  SwiftRipTests
//

import Testing
@testable import SwiftRip

struct RipStopRequestTests {

    @Test func aStopRunsItsHandlerOnce() async {
        await confirmation(expectedCount: 1) { handlerRan in
            let stopRequest = RipStopRequest()
            stopRequest.onRequest { handlerRan() }
            #expect(!stopRequest.isRequested)

            stopRequest.request()
            stopRequest.request()
            #expect(stopRequest.isRequested)
        }
    }

    /// The stop came while the process was launching, before anything could end it.
    @Test func aHandlerSetAfterTheStopRunsAtOnce() async {
        await confirmation(expectedCount: 1) { handlerRan in
            let stopRequest = RipStopRequest()
            stopRequest.request()
            stopRequest.onRequest { handlerRan() }
        }
    }
}
