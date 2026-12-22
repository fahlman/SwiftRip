//
//  RipPreflightCheck.swift
//  SwiftRip
//

import Foundation

nonisolated struct RipPreflightCheck {
    let configuration: RipConfiguration
    let fileManager: FileManager

    func failureMessage(input: DVDVolume, outputURL: URL) -> String? {
        if let outputDirectoryFailure = outputDirectoryFailureMessage(for: outputURL) {
            return outputDirectoryFailure
        }

        if !fileManager.isExecutableFile(atPath: configuration.handBrakeCLIPath) {
            return AppStrings.missingHandBrakeCLI(path: configuration.handBrakeCLIPath)
        }

        if !fileManager.fileExists(atPath: configuration.libdvdcssPath) {
            return AppStrings.missingLibdvdcss(path: configuration.libdvdcssPath)
        }

        if !fileManager.fileExists(atPath: configuration.presetURL.path) {
            return AppStrings.missingPreset(appName: RipConfiguration.appName, path: configuration.presetURL.path)
        }

        if !input.isAvailable(using: fileManager) {
            return AppStrings.dvdNoLongerAvailable
        }

        return nil
    }

    private func outputDirectoryFailureMessage(for outputURL: URL) -> String? {
        let directoryURL = outputURL.deletingLastPathComponent()
        var isDirectory: ObjCBool = false

        guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &isDirectory) else {
            return AppStrings.outputDirectoryMissing
        }

        guard isDirectory.boolValue else {
            return AppStrings.outputDirectoryNotFolder
        }

        return nil
    }
}

nonisolated struct RipPostflightCheck {
    let fileManager: FileManager

    func failureMessage(outputURL: URL) -> String? {
        do {
            let attributes = try fileManager.attributesOfItem(atPath: outputURL.path)
            if attributes[.type] as? FileAttributeType == .typeDirectory {
                return AppStrings.outputFileIsFolder(outputURL.path)
            }

            let fileSize = attributes[.size] as? NSNumber
            return (fileSize?.int64Value ?? 0) > 0 ? nil : AppStrings.outputFileEmpty(outputURL.path)
        } catch CocoaError.fileReadNoSuchFile {
            return AppStrings.outputFileMissing(outputURL.path)
        } catch {
            return AppStrings.outputFileNotReadable(outputURL.path, errorDescription: error.localizedDescription)
        }
    }
}
