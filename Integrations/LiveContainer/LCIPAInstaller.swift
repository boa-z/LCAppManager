import Darwin
import CoreFoundation
import Foundation

@MainActor
enum LCIPAInstaller {
    struct Prepared {
        let bundleIdentifier: String
        let directoryStem: String
        fileprivate let stagingDirectory: URL
        fileprivate let bundle: URL
        fileprivate let appInfo: LCAppInfo

        var hasSavedMetadata: Bool {
            FileManager.default.fileExists(atPath: bundle.appendingPathComponent("LCAppInfo.plist").path) ||
                appInfo.isHidden || appInfo.isLocked
        }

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
                        replacing previous: LCAppInfo?, skipSigning: Bool, progress: Progress,
                        requireSuccessfulSigning: Bool = false,
                        validateReplacement: (() -> Bool)? = nil) async throws -> Installed {
        guard isComponent(directory), directory.hasSuffix(".app"), directory.count > 4 else {
            throw "lc.appList.appInfoInitError".loc
        }
        let fileManager = FileManager.default
        let published = applications.appendingPathComponent(directory, isDirectory: true)
        let work = requireSuccessfulSigning
            ? applications.appendingPathComponent(".LCInstall-\(UUID().uuidString)", isDirectory: true)
            : nil
        if let work { try fileManager.createDirectory(at: work, withIntermediateDirectories: false) }
        defer { if let work { try? fileManager.removeItem(at: work) } }
        let destination = work?.appendingPathComponent(directory, isDirectory: true) ?? published
        let backup: URL?
        if let previous {
            guard let path = previous.bundlePath(),
                  URL(fileURLWithPath: path).standardizedFileURL.path == published.standardizedFileURL.path else {
                throw "lc.appList.appInfoInitError".loc
            }
            if requireSuccessfulSigning {
                backup = nil
            } else {
                let rollback = applications.appendingPathComponent(".LCInstall-Backup-\(UUID().uuidString)")
                try fileManager.moveItem(at: destination, to: rollback)
                backup = rollback
            }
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
        if requireSuccessfulSigning && !signing.success {
            throw (signing.message ?? "lc.signer.latestCertificateInvalidErr").loc
        }

        if let previous {
            preserveConfiguration(from: previous, in: info)
        } else {
            info.spoofSDKVersion = true
        }
        info.installationDate = .now
        if requireSuccessfulSigning {
            let metadataPath = destination.appendingPathComponent("LCAppInfo.plist").path
            guard let metadata = NSDictionary(contentsOfFile: metadataPath),
                  let revision = metadata["LCPatchRevision"] as? Int, revision > 0,
                  metadata["installationDate"] is Date else {
                throw "lc.appList.appInfoInitError".loc
            }
            if previous != nil {
                guard validateReplacement?() == true else {
                    throw "The installed copy changed or is running. Select the IPA again."
                }
                let exchanged = destination.withUnsafeFileSystemRepresentation { source in
                    published.withUnsafeFileSystemRepresentation { target in
                        renameatx_np(AT_FDCWD, source, AT_FDCWD, target, UInt32(RENAME_SWAP))
                    }
                }
                guard exchanged == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
            } else {
                try fileManager.moveItem(at: destination, to: published)
            }
            info.setBundlePath(published.path)
        }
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
        info.remark = previous.remark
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

@MainActor
@objc(LCManagerIPAInstallSession)
final class LCManagerIPAInstallSession: NSObject {
    private struct Copy {
        let url: URL
        let manifest: NSDictionary
        let metadata: NSDictionary
        let inode: NSNumber

        var isVisible: Bool {
            [manifest, metadata].allSatisfy { plist in
                ["isHidden", "isLocked"].allSatisfy { key in
                    guard let value = plist[key] else { return true }
                    guard let flag = value as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID() else {
                        return false
                    }
                    return !flag.boolValue
                }
            }
        }

        var isIdle: Bool {
            let containers = metadata["LCContainers"] as? [[String: Any]] ?? []
            let folders = containers.compactMap { $0["folderName"] as? String }
            if metadata["LCContainers"] != nil && folders.count != (metadata["LCContainers"] as? NSArray)?.count {
                return false
            }
            let defaultFolder = metadata["LCDataUUID"] as? String
            if metadata["LCDataUUID"] != nil && defaultFolder == nil { return false }
            return (folders + [defaultFolder].compactMap { $0 }).allSatisfy {
                LCSharedUtils.getContainerUsingLCScheme(withFolderName: $0) == nil
            }
        }
    }

    private struct Choice {
        let id = UUID().uuidString
        let root: URL
        let directory: String
        let copy: Copy?
    }

    private struct Review {
        let prepared: LCIPAInstaller.Prepared
        let choices: [Choice]
        let progress: Progress
    }

    private static var progress: Progress?
    private static var result: [String: Any] = [:]
    private static var review: Review?

    @objc class func status() -> NSDictionary {
        if let progress {
            return ["state": "installing", "fraction": progress.fractionCompleted]
        }
        return result as NSDictionary
    }

    @objc(startWithArchive:applications:sharedApplications:offersChoices:)
    class func start(archive: URL, applications: URL, sharedApplications: URL?, offersChoices: Bool) -> Bool {
        guard progress == nil, review == nil else { return false }
        let current = Progress.discreteProgress(totalUnitCount: 100)
        progress = current
        result = [:]
        Task {
            defer { progress = nil }
            do {
                let prepared = try await LCIPAInstaller.prepare(
                    archive, stagingRoot: archive.deletingLastPathComponent(), progress: current
                )
                defer { if review == nil { prepared.discard() } }
                let directory = "\(prepared.directoryStem).app"
                let roots = [applications, sharedApplications].compactMap { $0 }
                guard !prepared.hasSavedMetadata,
                      let copies = matchingCopies(prepared.bundleIdentifier, in: roots) else {
                    result = ["state": "hostReview"]
                    return
                }
                if copies.isEmpty && !FileManager.default.fileExists(atPath: applications.appendingPathComponent(directory).path) {
                    try await install(prepared, choice: Choice(root: applications, directory: directory, copy: nil),
                                      progress: current)
                    return
                }
                guard offersChoices, prepared.bundleIdentifier != "com.boa-z.LCAppManager",
                      copies.allSatisfy(\.isVisible) else {
                    result = ["state": "hostReview"]
                    return
                }
                let timestamp = "\(prepared.directoryStem)_\(Int(CFAbsoluteTimeGetCurrent()))"
                let newDirectory = FileManager.default.fileExists(atPath: applications.appendingPathComponent("\(timestamp).app").path)
                    ? "\(timestamp)_\(UUID().uuidString).app" : "\(timestamp).app"
                let additional = Choice(root: applications, directory: newDirectory, copy: nil)
                let replacements = copies.filter(\.isIdle).map { copy in
                    Choice(root: copy.url.deletingLastPathComponent(), directory: copy.url.lastPathComponent, copy: copy)
                }
                let choices = [additional] + replacements
                review = Review(prepared: prepared, choices: choices, progress: current)
                result = ["state": "choices", "choices": choices.map { choice in
                    ["id": choice.id, "directory": choice.directory,
                     "scope": choice.root.standardizedFileURL == applications.standardizedFileURL ? "private" : "shared",
                     "replaces": choice.copy != nil] as [String: Any]
                }]
            } catch {
                result = ["state": "failed", "message": error.localizedDescription]
            }
        }
        return true
    }

    @objc class func choose(_ id: String) -> Bool {
        guard let pending = review, let choice = pending.choices.first(where: { $0.id == id }) else { return false }
        review = nil
        progress = pending.progress
        Task {
            defer {
                pending.prepared.discard()
                progress = nil
            }
            do {
                try await install(pending.prepared, choice: choice, progress: pending.progress)
            } catch {
                result = ["state": "failed", "message": error.localizedDescription]
            }
        }
        return true
    }

    @objc class func discardReview() -> Bool {
        guard let pending = review else { return false }
        review = nil
        pending.prepared.discard()
        result = [:]
        return true
    }

    private class func install(_ prepared: LCIPAInstaller.Prepared, choice: Choice, progress: Progress) async throws {
        let previous: LCAppInfo?
        if let copy = choice.copy {
            guard stillCurrent(copy), let existing = LCAppInfo(bundlePath: copy.url.path) else {
                throw "The installed copy changed or is running. Select the IPA again."
            }
            previous = existing
        } else {
            previous = nil
        }
        let sharedDefaults = UserDefaults.lcShared() ?? LCUtils.appGroupUserDefault
        let installed = try await LCIPAInstaller.install(
            prepared, directory: choice.directory, in: choice.root, replacing: previous,
            skipSigning: previous?.dontSign == true || sharedDefaults.bool(forKey: "LCDontSignApp"),
            progress: progress, requireSuccessfulSigning: true,
            validateReplacement: { choice.copy.map(stillCurrent) == true }
        )
        if let schemes = installed.appInfo.urlSchemes() as? [String], !schemes.isEmpty {
            let registered = Set(sharedDefaults.stringArray(forKey: "LCGuestURLSchemes") ?? []).union(schemes)
            sharedDefaults.set(registered.sorted(), forKey: "LCGuestURLSchemes")
        }
        result = ["state": "installed"]
        result["message"] = installed.signingMessage
    }

    private class func stillCurrent(_ copy: Copy) -> Bool {
        guard let current = snapshot(at: copy.url) else { return false }
        return current.inode == copy.inode && current.manifest == copy.manifest &&
            current.metadata == copy.metadata && current.isVisible && current.isIdle
    }

    private class func matchingCopies(_ identifier: String, in roots: [URL]) -> [Copy]? {
        var copies: [Copy] = []
        var visited = Set<URL>()
        for root in roots.map(\.standardizedFileURL) where visited.insert(root).inserted {
            guard let children = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
                return nil
            }
            for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
                where child.pathExtension.lowercased() == "app" {
                guard let copy = snapshot(at: child),
                      let declared = copy.manifest["CFBundleIdentifier"] as? String else { return nil }
                let original = (copy.metadata["LCOrignalBundleIdentifier"] ?? copy.manifest["LCOrignalBundleIdentifier"]) as? String
                if identifier == (original ?? declared) { copies.append(copy) }
            }
        }
        return copies
    }

    private class func snapshot(at url: URL) -> Copy? {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink == false,
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let inode = attributes[.systemFileNumber] as? NSNumber,
              let manifest = plist(named: "Info.plist", in: url),
              manifest["LCBundleIdentifier"] == nil, manifest["LCPatchRevision"] == nil,
              let metadata = plist(named: "LCAppInfo.plist", in: url),
              let revision = metadata["LCPatchRevision"] as? NSNumber, CFGetTypeID(revision) == CFNumberGetTypeID(),
              metadata["LCOrignalBundleIdentifier"] == nil || metadata["LCOrignalBundleIdentifier"] is String else {
            return nil
        }
        return Copy(url: url, manifest: manifest as NSDictionary, metadata: metadata as NSDictionary, inode: inode)
    }

    private class func plist(named name: String, in bundle: URL) -> [String: Any]? {
        let url = bundle.appendingPathComponent(name)
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              let size = values.fileSize, size <= 1_000_000,
              let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }
}
