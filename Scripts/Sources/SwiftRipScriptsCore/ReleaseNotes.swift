/// Release notes written by the automatic update jobs.
public enum ReleaseNotes {
    public static func sparkleUpdate(
        appVersion: DottedVersion,
        sparkleVersion: String,
        sparkleTag: String,
        sparkleCommit: String,
        build: Int
    ) -> String {
        """
        # SwiftRip \(appVersion)

        This release updates the bundled Sparkle framework from its official upstream release.

        - Sparkle: \(sparkleVersion)
        - Sparkle source tag: \(sparkleTag)
        - Sparkle source commit: \(sparkleCommit)
        - SwiftRip build: \(build)

        """
    }

    public struct ToolsUpdate: Sendable {
        public var handBrakeVersion: String
        public var libdvdcssVersion: String
        public var packageVersion: String
        public var toolsRevision: String
        public var handBrakeSourceTag: String
        public var handBrakeSourceCommit: String
        public var libdvdcssSourceTag: String
        public var libdvdcssSourceCommit: String

        public init(
            handBrakeVersion: String, libdvdcssVersion: String, packageVersion: String, toolsRevision: String,
            handBrakeSourceTag: String, handBrakeSourceCommit: String,
            libdvdcssSourceTag: String, libdvdcssSourceCommit: String
        ) {
            self.handBrakeVersion = handBrakeVersion
            self.libdvdcssVersion = libdvdcssVersion
            self.packageVersion = packageVersion
            self.toolsRevision = toolsRevision
            self.handBrakeSourceTag = handBrakeSourceTag
            self.handBrakeSourceCommit = handBrakeSourceCommit
            self.libdvdcssSourceTag = libdvdcssSourceTag
            self.libdvdcssSourceCommit = libdvdcssSourceCommit
        }
    }

    public static func toolsUpdate(appVersion: DottedVersion, _ update: ToolsUpdate) -> String {
        """
        # SwiftRip \(appVersion)

        This release updates the bundled tools automatically from their upstream releases.

        - HandBrakeCLI: \(update.handBrakeVersion)
        - libdvdcss: \(update.libdvdcssVersion)
        - SwiftRip-Tools package: \(update.packageVersion)
        - SwiftRip-Tools revision: \(update.toolsRevision)
        - SwiftRip-HandBrake source: \(update.handBrakeSourceTag) (\(update.handBrakeSourceCommit))
        - SwiftRip-libdvdcss source: \(update.libdvdcssSourceTag) (\(update.libdvdcssSourceCommit))

        """
    }
}
