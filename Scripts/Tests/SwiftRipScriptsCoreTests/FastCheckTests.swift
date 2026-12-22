import Testing
@testable import SwiftRipScriptsCore

struct FastCheckTests {
    @Test func analyzesAndThenRunsTheUnitTests() {
        let steps = FastCheck.steps(project: "SwiftRip.xcodeproj", hasTools: true, derivedDataPath: nil)

        #expect(steps.map(\.arguments.first) == ["analyze", "test"])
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

    @Test func buildsWhereItsTold() {
        let steps = FastCheck.steps(project: "SwiftRip.xcodeproj", hasTools: true, derivedDataPath: ".build/DerivedData")

        for step in steps {
            let option = step.arguments.firstIndex(of: "-derivedDataPath")
            #expect(option.map { step.arguments[$0 + 1] } == ".build/DerivedData")
        }
    }
}
