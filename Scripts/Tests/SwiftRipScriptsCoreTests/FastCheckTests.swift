import Foundation
import Testing
@testable import SwiftRipScriptsCore

struct FastCheckTests {
    /// The screen tests take over the screen, so they're only compiled.
    @Test func runsTheUnitTestsAndCompilesTheScreenTests() {
        let steps = FastCheck.steps(project: "SwiftRip.xcodeproj", hasTools: true, derivedDataPath: nil)

        #expect(steps.map(\.arguments.first) == ["analyze", "test", "build-for-testing"])
        #expect(steps.map { $0.arguments.contains("SwiftRipUITests") } == [false, false, true])
        #expect(steps.allSatisfy { $0.environment["SWIFTRIP_SKIP_BUNDLED_TOOLS"] == nil })
        #expect(steps[1].arguments.contains("-only-testing:SwiftRipTests"))
        #expect(!steps[1].arguments.contains { $0.hasPrefix("-skip-testing") })
    }

    /// Without the tools the build has to be told so, or it fails.
    @Test func skipsOnlyWhatNeedsTheToolsWithoutThem() {
        let steps = FastCheck.steps(project: "SwiftRip.xcodeproj", hasTools: false, derivedDataPath: nil)

        #expect(steps.allSatisfy { $0.environment["SWIFTRIP_SKIP_BUNDLED_TOOLS"] == "1" })
        #expect(steps[1].arguments.filter { $0.hasPrefix("-skip-testing") } == ["-skip-testing:SwiftRipTests/BundleIntegrityTests"])
    }

    /// Only a package that can't be downloaded may be left out. One that's there but
    /// fails its checks has to stop the check, or a bad update would pass.
    @Test func onlyAMissingPackageCanBeLeftOut() throws {
        try withTemporaryDirectory(prefix: "fetch") { folder in
            func script(exitingWith status: Int) throws -> URL {
                let script = folder.appending(path: "fetch-\(status).zsh")
                try script.writeText("#!/bin/zsh\nexit \(status)\n")
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
                return script
            }

            let hasTools = try FastCheck.fetchTools(with: script(exitingWith: 0))
            #expect(hasTools)
            let hasMissingTools = try FastCheck.fetchTools(with: script(exitingWith: 69))
            #expect(!hasMissingTools)
            #expect(throws: ScriptFailure.self) { try FastCheck.fetchTools(with: script(exitingWith: 1)) }
        }
    }

    /// The fetch script is a copy, so this notices if SwiftRip-Tools picks another status.
    @Test func theFetchScriptReportsAMissingPackageThisWay() throws {
        let common = try String(contentsOf: Repository.current().path("SwiftRip-Tools/Scripts/lib/common.zsh"), encoding: .utf8)
        #expect(common.contains("\nPACKAGE_UNAVAILABLE_STATUS=\(FastCheck.packageUnavailableStatus)\n"))
    }

    @Test func buildsWhereItsTold() {
        let steps = FastCheck.steps(project: "SwiftRip.xcodeproj", hasTools: true, derivedDataPath: ".build/DerivedData")

        for step in steps {
            let option = step.arguments.firstIndex(of: "-derivedDataPath")
            #expect(option.map { step.arguments[$0 + 1] } == ".build/DerivedData")
        }
    }
}
