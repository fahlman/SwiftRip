//
//  BundleIntegrityTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

struct BundleIntegrityTests {

    @Test func productionConfigurationReferencesBundledToolsAndPreset() {
        let configuration = RipConfiguration.production

        #expect(configuration.handBrakeCLIPath.hasSuffix("/\(RipConfiguration.handBrakeCLIExecutableName)"))
        #expect(configuration.libdvdcssPath.hasSuffix("/\(RipConfiguration.libdvdcssLibraryName)"))
        #expect(configuration.libdvdcssPath.contains("/Contents/Frameworks/"))
        #expect(configuration.presetURL.lastPathComponent == "\(RipConfiguration.presetResourceName).\(RipConfiguration.presetFileExtension)")
    }

    /// The shared rules for Sparkle ask for these settings and no others. With them, Sparkle
    /// asks before it checks by itself and before it installs anything, and it trusts only a
    /// feed signed for SwiftRip.
    @Test func appBundleContainsSparkleConfiguration() throws {
        let infoDictionary = try #require(Bundle.main.infoDictionary)
        let expectedSettings: NSDictionary = [
            "SUAllowsAutomaticUpdates": false,
            "SUAllowsPackageUpdates": false,
            "SUEnableInstallerLauncherService": true,
            "SUFeedURL": "https://fahlman.github.io/SwiftRip/appcast.xml",
            "SUPublicEDKey": "sMmU/N+9HqwHhHkwmkXaB7tNNggc7oVVSDand45m760=",
            "SURequireFeedBundleIdentifier": true,
            "SURequireSignedFeed": true,
            "SUVerifyUpdateBeforeExtraction": true
        ]

        let sparkleSettings = infoDictionary.filter { $0.key.hasPrefix("SU") } as NSDictionary
        #expect(sparkleSettings == expectedSettings)
    }

    @Test func appBundleDeclaresMacAppCategory() throws {
        let infoDictionary = try #require(Bundle.main.infoDictionary)

        #expect(infoDictionary["LSApplicationCategoryType"] as? String == "public.app-category.video")
    }

    /// A screen test closes any running app that has the tested app's bundle ID, so
    /// Debug builds have their own. Release builds keep the one people have installed.
    @Test func onlyDebugBuildsHaveTheirOwnBundleID() {
        #if DEBUG
        let expected = "fahlsing.com.SwiftRip.debug"
        #else
        let expected = "fahlsing.com.SwiftRip"
        #endif
        #expect(Bundle.main.bundleIdentifier == expected)
    }

    @Test func bundledToolsAndPresetExist() {
        let configuration = RipConfiguration.production
        let fileManager = FileManager.default
        let legacyMacOSLibdvdcssPath = URL(fileURLWithPath: configuration.handBrakeCLIPath)
            .deletingLastPathComponent()
            .appendingPathComponent(RipConfiguration.libdvdcssLibraryName)
            .path

        #expect(fileManager.isExecutableFile(atPath: configuration.handBrakeCLIPath))
        #expect(fileManager.fileExists(atPath: configuration.libdvdcssPath))
        #expect(!fileManager.fileExists(atPath: legacyMacOSLibdvdcssPath))
        #expect(fileManager.fileExists(atPath: configuration.presetURL.path))
    }

    @Test func bundledHandBrakeLoadsLibdvdcssFromFrameworks() throws {
        let handBrakeCLIData = try Data(contentsOf: URL(fileURLWithPath: RipConfiguration.production.handBrakeCLIPath))
        let binaryText = String(decoding: handBrakeCLIData, as: UTF8.self)

        #expect(binaryText.contains("@executable_path/../Frameworks/libdvdcss.2.dylib"))
        #expect(!binaryText.contains("/usr/local/lib/libdvdcss.2.dylib"))
    }

    @Test func bundledPresetIsReadableJSON() throws {
        let data = try Data(contentsOf: RipConfiguration.production.presetURL)
        let jsonObject = try JSONSerialization.jsonObject(with: data)

        #expect(jsonObject is [String: Any])
    }

    @Test func bundledPresetTargetsAppleDevices() throws {
        let preset = try bundledPreset()

        #expect(preset["PresetName"] as? String == "SwiftRip")
        #expect(preset["FileFormat"] as? String == "av_mp4")
        #expect(preset["Optimize"] as? Bool == true)
        #expect(preset["VideoEncoder"] as? String == "vt_h265")
        #expect(preset["VideoQualitySlider"] as? Int == 60)
        #expect(preset["VideoColorRange"] as? String == "limited")
        #expect(preset["SubtitleAddForeignAudioSearch"] as? Bool == false)
        #expect(preset["SubtitleBurnBehavior"] as? String == "foreign")

        let audioList = try #require(preset["AudioList"] as? [[String: Any]])
        #expect(audioList.count == 2)
        #expect(audioList.first?["AudioEncoder"] as? String == "ca_aac")
        #expect(audioList.first?["AudioMixdown"] as? String == "stereo")
        #expect(audioList.first?["AudioBitrate"] as? Int == 192)
        #expect(audioList.last?["AudioEncoder"] as? String == "copy:ac3")
    }

    @Test func bundledLicenseNoticesExistAndAreNonEmpty() throws {
        let licenseNames = [
            "LICENSE",
            "Sparkle_LICENSE",
            "HandBrake_COPYING",
            "HandBrake_LIBRARY_LICENSES",
            "libdvdcss_COPYING"
        ]

        for licenseName in licenseNames {
            let licenseURL = try #require(Bundle.main.url(forResource: licenseName, withExtension: nil))
            let attributes = try FileManager.default.attributesOfItem(atPath: licenseURL.path)
            let fileSize = try #require(attributes[.size] as? Int)

            #expect(fileSize > 0)
        }
    }

    @Test func bundledSwiftRipLicenseIsTheMITNotice() throws {
        let licenseURL = try #require(Bundle.main.url(forResource: "LICENSE", withExtension: nil))
        let license = try String(contentsOf: licenseURL, encoding: .utf8)

        #expect(license.hasPrefix("MIT License"))
        #expect(license.contains("Copyright (c) 2026 Ryan Fahlsing"))
        #expect(license.contains("Permission is hereby granted, free of charge"))
        #expect(license.contains("The above copyright notice and this permission notice shall be included"))
        #expect(license.contains("WITHOUT WARRANTY OF ANY KIND"))
    }

    private func bundledPreset() throws -> [String: Any] {
        let data = try Data(contentsOf: RipConfiguration.production.presetURL)
        let jsonObject = try JSONSerialization.jsonObject(with: data)
        let json = try #require(jsonObject as? [String: Any])
        let presetList = try #require(json["PresetList"] as? [[String: Any]])
        let rootPreset = try #require(presetList.first)
        let children = try #require(rootPreset["ChildrenArray"] as? [[String: Any]])

        return try #require(children.first)
    }
}
