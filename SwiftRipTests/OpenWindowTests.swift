//
//  OpenWindowTests.swift
//  SwiftRipTests
//

import CoreGraphics
import Testing

/// The screen tests close a Finder window only if it's surely new. No window is opened here.
struct OpenWindowTests {
    private static let place = CGRect(x: 100, y: 100, width: 800, height: 500)
    private static let otherPlace = CGRect(x: 130, y: 130, width: 800, height: 500)

    private static let older = OpenWindow(number: 1, frame: otherPlace, isVisible: true)
    private static let minimized = OpenWindow(number: 2, frame: otherPlace, isVisible: false)
    private static let new = OpenWindow(number: 3, frame: place, isVisible: true)

    @Test(arguments: [[], [older], [older, minimized]] as [[OpenWindow]])
    func aNewWindowIsNew(_ earlier: [OpenWindow]) {
        #expect(OpenWindow.isNew(at: Self.place, among: earlier + [Self.new], since: earlier))
    }

    /// The window showed another folder before, so its title doesn't tell that it's older.
    /// macOS can number windows with tabs in several ways, and none of them makes it new.
    @Test(arguments: [
        // The window keeps its number.
        [OpenWindow(number: 1, frame: place, isVisible: true)],
        // The tab has a number of its own, and the window's old one is hidden behind it.
        [new, OpenWindow(number: 1, frame: place, isVisible: false)],
        // The same, but the hidden one is somewhere else.
        [new, OpenWindow(number: 1, frame: otherPlace, isVisible: false)],
        // The old one is gone.
        [new],
        // Both are visible, in the same place.
        [new, OpenWindow(number: 1, frame: place, isVisible: true)]
    ] as [[OpenWindow]])
    func anOlderWindowWithANewTabIsNotNew(_ now: [OpenWindow]) {
        let earlier = [OpenWindow(number: 1, frame: Self.place, isVisible: true)]
        #expect(!OpenWindow.isNew(at: Self.place, among: now, since: earlier))
    }

    /// The tab brought it back, so no visible window went away.
    @Test func aMinimizedWindowWithANewTabIsNotNew() {
        let earlier = [Self.older, OpenWindow(number: 2, frame: Self.place, isVisible: false)]

        let sameNumber = [Self.older, OpenWindow(number: 2, frame: Self.place, isVisible: true)]
        #expect(!OpenWindow.isNew(at: Self.place, among: sameNumber, since: earlier))
        #expect(!OpenWindow.isNew(at: Self.place, among: earlier + [Self.new], since: earlier))
    }

    @Test func itIsNotNewWithoutEnoughToGoBy() {
        #expect(!OpenWindow.isNew(at: Self.place, among: [Self.new], since: nil))
        #expect(!OpenWindow.isNew(at: Self.place, among: nil, since: []))
        #expect(!OpenWindow.isNew(at: Self.place, among: [Self.older], since: []))
    }
}
