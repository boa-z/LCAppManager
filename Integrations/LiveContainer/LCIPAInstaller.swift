import Foundation

@MainActor
enum LCIPAInstaller {
    struct Prepared {
        let bundleIdentifier: String
        let directoryStem: String
        fileprivate let stagingDirectory: URL
        fileprivate let bundle: URL
        fileprivate let appInfo: LCAppInfo

        func discard() {
            try? FileManager.default.removeItem(at: stagingDirectory)
        }
    }

    struct Installed {
        let appInfo: LCAppInfo
        let signingMessage: String?
    }

    static func prepare(_ archive: URL, stagingRoot: URL, progress: Progress) async throws -> Prepared {
        let fileManager = FileManager.default
        let stage = stagingRoot.appendingPathComponent("LCInstall-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stage, withIntermediateDirectories: false)

        do {
            let extractionProgress = Progress.discreteProgress(totalUnitCount: 0)
            progress.addChild(extractionProgress, withPendingUnitCount: 80)
            guard await extractArchive(archive, to: stage, progress: extractionProgress) == 0 else {
                throw "lc.appList.urlFileIsNotIpaError".loc
            }
            let payload = stage.appendingPathComponent("Payload", isDirectory: true)
            guard try isDirectory(payload),
                  let bundle = try fileManager.contentsOfDirectory(
                    at: payload, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                  ).first(where: { try $0.pathExtension == "app" && isDirectory($0) }) else {
                throw "lc.appList.bundleNotFondError".loc
            }
            let manifest = bundle.appendingPathComponent("Info.plist")
            let manifestValues = try manifest.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard manifestValues.isRegularFile == true, manifestValues.isSymbolicLink == false,
                  let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: manifest),
                                                                         format: nil) as? [String: Any],
                  let declaredIdentifier = plist["CFBundleIdentifier"] as? String, !declaredIdentifier.isEmpty,
                  let executableName = plist["CFBundleExecutable"] as? String,
                  isComponent(executableName) else {
                throw "lc.appList.infoPlistCannotReadError".loc
            }
            let executable = bundle.appendingPathComponent(executableName)
            let executableValues = try executable.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard executableValues.isRegularFile == true, executableValues.isSymbolicLink == false,
                  let info = LCAppInfo(bundlePath: bundle.path),
                  let identifier = info.bundleIdentifier() else {
                throw "lc.appList.infoPlistCannotReadError".loc
            }
            let stem = identifier.sanitizeNonACSII()
            guard isComponent(stem) else { throw "lc.appList.infoPlistCannotReadError".loc }
            return Prepared(bundleIdentifier: identifier, directoryStem: stem,
                            stagingDirectory: stage, bundle: bundle, appInfo: info)
        } catch {
            try? fileManager.removeItem(at: stage)
            throw error
        }
    }

    static func install(_ prepared: Prepared, directory: String, in applications: URL,
                        replacing previous: LCAppInfo?, skipSigning: Bool, progress: Progress) async throws -> Installed {
        guard isComponent(directory), directory.hasSuffix(".app"), directory.count > 4 else {
            throw "lc.appList.appInfoInitError".loc
        }
        let fileManager = FileManager.default
        let destination = applications.appendingPathComponent(directory, isDirectory: true)
        let backup: URL?
        if let previous {
            guard let path = previous.bundlePath(),
                  URL(fileURLWithPath: path).standardizedFileURL.path == destination.standardizedFileURL.path else {
                throw "lc.appList.appInfoInitError".loc
            }
            let rollback = applications.appendingPathComponent(".LCInstall-Backup-\(UUID().uuidString)")
            try fileManager.moveItem(at: destination, to: rollback)
            backup = rollback
        } else {
            backup = nil
        }
        do {
            try fileManager.moveItem(at: prepared.bundle, to: destination)
        } catch {
            if let backup { try fileManager.moveItem(at: backup, to: destination) }
            throw error
        }

        let info = prepared.appInfo
        info.setBundlePath(destination.path)
        info.relativeBundlePath = directory
        if skipSigning { info.dontSign = true }
        let signing: (success: Bool, message: String?) = await withCheckedContinuation { continuation in
            info.patchExecAndSignIfNeed(completionHandler: { success, message in
                continuation.resume(returning: (success, message))
            }, progressHandler: { child in
                if let child { progress.addChild(child, withPendingUnitCount: 20) }
            }, forceSign: false)
        }

        if let previous {
            preserveConfiguration(from: previous, in: info)
        } else {
            info.spoofSDKVersion = true
        }
        info.installationDate = .now
        if let backup { try? fileManager.removeItem(at: backup) }
        let message = signing.message.map { message in
            signing.success ? "\("lc.appList.signSuccessWithError".loc)\n\n\(message)" : message.loc
        }
        return Installed(appInfo: info, signingMessage: message)
    }

    private static func isComponent(_ name: String) -> Bool {
        !name.isEmpty && name != "." && name != ".." && !name.contains("/") &&
            !name.contains("\\") && !name.contains("\0")
    }

    private static func isDirectory(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private nonisolated static func extractArchive(_ archive: URL, to destination: URL, progress: Progress) async -> Int32 {
        await Task.detached(priority: .userInitiated) {
            extract(archive.path, destination.path, progress)
        }.value
    }

    private static func preserveConfiguration(from previous: LCAppInfo, in info: LCAppInfo) {
        info.autoSaveDisabled = true
        info.isLocked = previous.isLocked
        info.isHidden = previous.isHidden
        info.isShared = previous.isShared
        info.containerInfo = previous.containerInfo
        info.tweakFolder = previous.tweakFolder
        info.dataUUID = previous.dataUUID
        info.spoofSDKVersion = previous.spoofSDKVersion
        info.doSymlinkInbox = previous.doSymlinkInbox
        info.selectedLanguage = previous.selectedLanguage
        info.orientationLock = previous.orientationLock
        info.dontInjectTweakLoader = previous.dontInjectTweakLoader
        info.hideLiveContainer = previous.hideLiveContainer
        info.dontLoadTweakLoader = previous.dontLoadTweakLoader
        info.doUseLCBundleId = previous.doUseLCBundleId
        info.fixFilePickerNew = previous.fixFilePickerNew
        info.fixLocalNotification = previous.fixLocalNotification
        info.fixBackgroundTaskIdentifiers = previous.fixBackgroundTaskIdentifiers
        info.isJITNeeded = previous.isJITNeeded
        info.jitLaunchScriptJs = previous.jitLaunchScriptJs
        info.helperProcessesSupport = previous.helperProcessesSupport
        info.multitaskSpecified = previous.multitaskSpecified
        info.classicMode = previous.classicMode
        info.lastLaunched = previous.lastLaunched
        info.autoSaveDisabled = false
        info.save()
    }
}
