import Foundation
import Testing
@testable import SwiftRipScriptsCore

/// The shell scripts that put the bundled tools in place for an app build. They run in a
/// copy of their folder, on small stand-ins for the tools, which are never run.
struct BundledToolsTests {
    private let folder: TemporaryDirectory
    private var root: URL { folder.url }
    private var artifacts: URL { root.appending(path: "Artifacts/macos-arm64") }

    init() throws {
        folder = try TemporaryDirectory(prefix: "bundled-tools")
        try FileManager.default.copyItem(
            at: Repository.current().path("SwiftRip-Tools/Scripts"),
            to: folder.url.appending(path: "Scripts")
        )
    }

    /// Neither a path of the library's own nor one that only starts in a macOS folder makes
    /// it a library that users' Macs have.
    @Test(arguments: ["/opt/homebrew/lib/libextra.dylib", "@rpath/libextra.dylib", "/usr/lib/../../opt/libextra.dylib"])
    func refusesAToolThatLoadsALibraryMacOSDoesNotHave(_ library: String) throws {
        let extra = try loading(library)

        try makeTools(in: artifacts, handBrakeOptions: extra)
        let handBrake = try run("verify-swiftrip-tools.zsh")
        #expect(handBrake.contains("ERROR: HandBrakeCLI loads libraries that macOS does not provide:\n\(library)\n"), "\(handBrake)")

        try makeTools(in: artifacts, libdvdcssOptions: extra)
        let libdvdcss = try run("verify-swiftrip-tools.zsh")
        #expect(libdvdcss.contains("ERROR: libdvdcss.2.dylib loads libraries that macOS does not provide:\n\(library)\n"), "\(libdvdcss)")

        try makeTools(in: artifacts)
        let neither = try run("verify-swiftrip-tools.zsh")
        #expect(neither.contains("SwiftRip-Tools artifacts verified."), "\(neither)")
    }

    /// The tools that are there stay until a package has the right checksum and its tools pass.
    @Test func onlyAGoodPackageReplacesTheTools() throws {
        try pin("good")
        let installed = try run("fetch-swiftrip-tools.zsh")
        #expect(installed.contains("SwiftRip-Tools fetch complete."), "\(installed)")
        let tool = artifacts.appending(path: "HandBrakeCLI")
        let good = try Data(contentsOf: tool)

        try pin("unusable", handBrakeOptions: loading("/opt/homebrew/lib/libextra.dylib"))
        let unusable = try run("fetch-swiftrip-tools.zsh")
        #expect(unusable.contains("ERROR: HandBrakeCLI loads libraries"), "\(unusable)")
        #expect(try Data(contentsOf: tool) == good)

        try pin("changed", checksum: String(repeating: "0", count: 64))
        let changed = try run("fetch-swiftrip-tools.zsh")
        #expect(changed.contains("ERROR: SwiftRip-Tools package checksum mismatch"), "\(changed)")
        #expect(try Data(contentsOf: tool) == good)
        #expect(!root.appending(path: "Packages/changed.tar.gz").exists)

        let left = try FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Artifacts").path)
        #expect(left == ["macos-arm64"])
    }

    /// Runs one of the scripts, and returns everything it printed, whether it passed or not.
    private func run(_ script: String) throws -> String {
        try Tool.output("/bin/zsh", ["-c", "\"$0\" 2>&1 || true", root.appending(path: "Scripts/\(script)").path])
    }

    /// Packages stand-ins for the tools, and makes the manifest name that package.
    private func pin(_ name: String, handBrakeOptions: [String] = [], checksum: String? = nil) throws {
        let contents = root.appending(path: "Contents/\(name)")
        try makeTools(in: contents.appending(path: "macos-arm64"), handBrakeOptions: handBrakeOptions)
        let package = root.appending(path: "\(name).tar.gz")
        try Tool.run("/usr/bin/tar", ["-czf", package.path, "-C", contents.path, "macos-arm64"])

        let checksum = try checksum ?? sha256(of: package)
        let manifest = root.appending(path: "Manifest/swiftrip-tools.json")
        try FileManager.default.createDirectory(at: manifest.deletingLastPathComponent(), withIntermediateDirectories: true)
        try manifest.writeText("""
            {
              "version": "\(name)",
              "artifactName": "\(name).tar.gz",
              "url": "\(package.absoluteString)",
              "sha256": "\(checksum)"
            }
            """)
    }

    private func makeTools(in folder: URL, handBrakeOptions: [String] = [], libdvdcssOptions: [String] = []) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try compile("""
            __attribute__((used)) static const char library[] = "@executable_path/../Frameworks/libdvdcss.2.dylib";
            int main(void) { return 0; }
            """, to: folder.appending(path: "HandBrakeCLI"), options: handBrakeOptions)
        try compile(
            "int dvdcss(void) { return 0; }",
            to: folder.appending(path: "libdvdcss.2.dylib"),
            options: ["-dynamiclib", "-install_name", "@rpath/libdvdcss.2.dylib"] + libdvdcssOptions
        )
    }

    /// Options that make a tool load a library from this path.
    private func loading(_ library: String) throws -> [String] {
        let extra = root.appending(path: "libextra.dylib")
        try compile("int extra(void) { return 0; }", to: extra, options: ["-dynamiclib", "-install_name", library])
        return ["-Wl,-needed_library,\(extra.path)"]
    }

    private func compile(_ source: String, to file: URL, options: [String]) throws {
        let code = root.appending(path: "\(UUID().uuidString).c")
        try code.writeText(source)
        try Tool.run("/usr/bin/xcrun", ["clang", "-arch", "arm64"] + options + [code.path, "-o", file.path])
    }
}
