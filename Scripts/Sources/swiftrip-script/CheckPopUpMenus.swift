import AppKit
import ApplicationServices
import SwiftRipScriptsCore
import Synchronization

/// Opens each pop-up menu in Settings through the actions that macOS offers VoiceOver, and
/// not with the mouse. The screen tests can't do this: XCTest doesn't say which actions a
/// button offers.
struct CheckPopUpMenus {
    static let usage = """
    Usage: Scripts/swiftrip-script check-pop-up-menus --app PATH

    Opens a Debug copy of SwiftRip on the screen, and opens and uses each pop-up menu in
    Settings through the actions that VoiceOver gets for it. The copy has settings of its own.
    macOS must already allow this process to use accessibility. It never asks for that.
    It stops if another Debug copy is open or gets opened, and it quits only its own.

    Options:
      --app PATH          Debug SwiftRip.app to open.
      -h, --help          Show this help.
    """

    struct Options {
        var app: URL?

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--app": options.app = URL(fileURLWithPath: try arguments.value(for: argument))
                case "-h", "--help":
                    print(usage)
                    return nil
                default: try OptionParsing.unknown(argument, usage: usage)
                }
            }
            return options
        }
    }

    let options: Options

    func run() throws {
        guard let app = options.app?.standardizedFileURL else {
            throw ScriptFailure("ERROR: Missing required value: --app")
        }
        guard Bundle(url: app)?.bundleIdentifier == debugBundleIdentifier else {
            throw ScriptFailure("ERROR: Not a Debug copy of SwiftRip:\n\(app.path)")
        }
        guard AXIsProcessTrusted() else {
            throw ScriptFailure("ERROR: macOS doesn't allow this process to use accessibility. SwiftRip wasn't opened.")
        }
        // The screen tests may have ended only just now.
        guard waitUntil({ Self.openCopies.isEmpty }) else {
            throw ScriptFailure("ERROR: A Debug copy of SwiftRip is already open.")
        }

        let copy = try OwnCopy(openNewCopy(of: app), openedFrom: app) { Self.openCopies }
        let result = Result { try useEveryPopUp(in: copy) }
        guard copy.quit(waitUntil: waitUntil) else {
            if case .failure(let failure) = result { say("\(failure)") }
            throw ScriptFailure("ERROR: The SwiftRip that this opened won't quit (process \(copy.processIdentifier)).")
        }
        try result.get()
    }

    private static var openCopies: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: debugBundleIdentifier)
    }

    /// Opens a new copy with the same switches as in the screen tests, and returns the very
    /// process that macOS opened for this.
    private func openNewCopy(of app: URL) throws -> NSRunningApplication {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.addsToRecentItems = false
        configuration.environment = [
            "SWIFTRIP_APP_SETTINGS_SUITE": "CheckPopUpMenus.\(UUID().uuidString)",
            "SWIFTRIP_SUPPRESS_USAGE_NOTICE": "1",
            "SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"
        ]
        configuration.arguments = ["-SUEnableAutomaticChecks", "NO", "-AppleLanguages", "(en)"]

        let answer = OpeningAnswer()
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { copy, error in
            answer.receive(copy, error)
        }
        guard let result = waitFor({ answer.result }) else {
            // Whatever opens after this can't be told from a copy that somebody else opened.
            throw ScriptFailure("ERROR: macOS didn't open SwiftRip in time. If a Debug copy opens now, quit it by hand.")
        }
        return try result.get()
    }

    private func useEveryPopUp(in copy: OwnCopy<NSRunningApplication>) throws {
        let application = Element(AXUIElementCreateApplication(copy.processIdentifier))
        try openSettings(of: application, in: copy)
        var problems: [String] = []
        for (page, identifier) in [("Files", "filenameFormatPicker"), ("Completion", "completionSoundPicker")] {
            let popUp = try showPopUp(identifier, on: page, of: application, in: copy)
            problems += try use(popUp, named: identifier, in: copy)
        }
        guard problems.isEmpty else {
            throw ScriptFailure("ERROR: " + problems.joined(separator: "\nERROR: "))
        }
        say("Every pop-up menu in Settings opens through each of these actions.")
    }

    private func openSettings(of app: Element, in copy: OwnCopy<NSRunningApplication>) throws {
        // The first menu is Apple's, and the second is SwiftRip's.
        let settings = waitFor {
            app.children.first { $0.role == "AXMenuBar" }?
                .children.dropFirst().first?
                .everything.first { $0.text("AXMenuItemCmdChar") == "," }
        }
        guard let settings else {
            throw ScriptFailure("ERROR: No Settings command in SwiftRip's menu.")
        }
        try copy.checkThatItIsTheOnlyOne()
        settings.perform("AXPress")
    }

    private func showPopUp(
        _ identifier: String,
        on page: String,
        of app: Element,
        in copy: OwnCopy<NSRunningApplication>
    ) throws -> Element {
        let tab = waitFor {
            app.windowParts.filter { $0.role == "AXToolbar" }.flatMap(\.everything).first {
                [$0.text("AXTitle"), $0.text("AXDescription")].contains(page) && $0.actions.contains("AXPress")
            }
        }
        guard let tab else {
            throw ScriptFailure("ERROR: No \(page) page in Settings. SwiftRip shows:\n\(app.summary)")
        }
        try copy.checkThatItIsTheOnlyOne()
        tab.perform("AXPress")
        let popUp = waitFor {
            app.windowParts.first { $0.role == "AXPopUpButton" && $0.text("AXIdentifier") == identifier }
        }
        guard let popUp else {
            throw ScriptFailure("ERROR: No \(identifier) on the \(page) page. SwiftRip shows:\n\(app.summary)")
        }
        return popUp
    }

    /// Opens the menu through each action that can open one, chooses something else in it, and
    /// says what went wrong.
    private func use(_ popUp: Element, named name: String, in copy: OwnCopy<NSRunningApplication>) throws -> [String] {
        let actions = popUp.actions
        say("\(name): \(popUp.role ?? "no role"), \"\(popUp.name)\", value \"\(popUp.text("AXValue") ?? "none")\", actions \(actions)")
        let openingActions = ["AXPress", "AXShowMenu"].filter { actions.contains($0) }
        guard !openingActions.isEmpty else {
            return ["\(name) offers no action that opens its menu."]
        }

        var problems: [String] = []
        for action in openingActions {
            let listsClosedMenu = !popUp.menuItems.isEmpty
            func isOpen() -> Bool {
                hasMenuOnScreen(copy.processIdentifier) || (!listsClosedMenu && !popUp.menuItems.isEmpty)
            }

            // The app answers only when the menu closes again, so this can report a timeout
            // for a menu that did open.
            try copy.checkThatItIsTheOnlyOne()
            let answer = popUp.perform(action)
            guard waitUntil(isOpen) else {
                problems.append("\(action) didn't open the menu of \(name) (answer \(answer.rawValue)).")
                continue
            }
            let oldValue = popUp.text("AXValue")
            let choice = waitFor { popUp.menuItems.first { !$0.name.isEmpty && $0.name != oldValue } }
            guard let choice else {
                problems.append("\(action) opened the menu of \(name), but nothing in it can be chosen:\n\(popUp.summary)")
                continue
            }
            let title = choice.name
            try copy.checkThatItIsTheOnlyOne()
            choice.perform("AXPress")
            guard waitUntil({ popUp.text("AXValue") == title }), waitUntil({ !isOpen() }) else {
                problems.append("\(action) opened the menu of \(name), but choosing \"\(title)\" left \"\(popUp.text("AXValue") ?? "none")\".")
                continue
            }
            say("  \(action) opened the menu, and choosing \"\(title)\" changed the setting.")
        }
        return problems
    }

    private func hasMenuOnScreen(_ processIdentifier: pid_t) -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains {
            $0["kCGWindowOwnerPID"] as? Int == Int(processIdentifier)
                && $0["kCGWindowLayer"] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow))
        }
    }
}

/// What macOS says about opening the copy. It says it on a thread of its own.
private final class OpeningAnswer: Sendable {
    private let answer = Mutex<Result<NSRunningApplication, any Error>?>(nil)

    var result: Result<NSRunningApplication, any Error>? {
        answer.withLock { $0 }
    }

    func receive(_ copy: NSRunningApplication?, _ error: (any Error)?) {
        let result: Result<NSRunningApplication, any Error> = if let copy {
            .success(copy)
        } else {
            .failure(error ?? ScriptFailure("ERROR: macOS didn't open SwiftRip."))
        }
        answer.withLock { $0 = result }
    }
}

/// A part of an app, as macOS describes it to VoiceOver.
private struct Element {
    private let reference: AXUIElement

    init(_ reference: AXUIElement) {
        self.reference = reference
    }

    var role: String? { text("AXRole") }

    /// Its title, or else its description. Which one an element has depends on its kind.
    var name: String {
        [text("AXTitle"), text("AXDescription")].compactMap(\.self).first { !$0.isEmpty } ?? ""
    }

    var children: [Element] {
        (value("AXChildren") as? [AXUIElement] ?? []).map { Element($0) }
    }

    /// This element and all that's in it.
    var everything: [Element] {
        [self] + children.flatMap(\.everything)
    }

    /// For an app: all that's in its windows, without the menu bar.
    var windowParts: [Element] {
        children.filter { $0.role == "AXWindow" }.flatMap(\.everything)
    }

    var menuItems: [Element] {
        everything.filter { $0.role == "AXMenuItem" }
    }

    var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(reference, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    /// One line for each part, to show why a search found nothing.
    var summary: String {
        (role == "AXApplication" ? windowParts : everything)
            .map { "\($0.role ?? "no role") \"\($0.name)\" \($0.text("AXIdentifier") ?? "") \($0.actions)" }
            .joined(separator: "\n")
    }

    func text(_ attribute: String) -> String? {
        value(attribute) as? String
    }

    @discardableResult
    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(reference, action as CFString)
    }

    private func value(_ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(reference, attribute as CFString, &value) == .success else { return nil }
        return value
    }
}

/// Asks again until there's an answer or 20 seconds have passed.
private func waitFor<Found>(_ find: () -> Found?) -> Found? {
    let deadline = Date.now.addingTimeInterval(20)
    while Date.now < deadline {
        if let found = find() { return found }
        // macOS tells this process about opened and closed apps through its run loop.
        RunLoop.current.run(until: Date.now.addingTimeInterval(0.1))
        Thread.sleep(forTimeInterval: 0.1)
    }
    return find()
}

private func waitUntil(_ condition: () -> Bool) -> Bool {
    waitFor { condition() ? true : nil } ?? false
}
