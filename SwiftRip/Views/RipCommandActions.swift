//
//  RipCommandActions.swift
//  SwiftRip
//

import SwiftUI

struct RipCommandActions {
    let availability: RipCommandAvailability
    let chooseDVD: @MainActor () -> Void
    let rip: @MainActor () -> Void
    let stop: @MainActor () -> Void
    let eject: @MainActor () -> Void
    let revealOutput: @MainActor () -> Void
    let revealLog: @MainActor () -> Void
}

extension FocusedValues {
    @Entry var ripCommandActions: RipCommandActions?
}
