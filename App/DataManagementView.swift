import LCManagerKit
import SwiftUI
import UIKit

struct DataManagementView: View {
    let artworkDidChange: () -> Void
    @State private var busy = false
    @State private var review: HostActionClient.UnusedDataReview?
    @State private var error = false
    @State private var outcome: HostActionClient.UnusedDataCleanup?
    @State private var canMove = false
    @State private var canTransfer = false
    @State private var moveFailed = false
    @State private var migration: HostActionClient.DanglingFolderMigration?
    @State private var transferResult: HostActionClient.AppGroupTransferResult?
    @State private var transferFailed = false
    @State private var canClearIconCache = false
    @State private var iconCacheCleanupFailed = false
    @State private var canClearTemporaryFiles = false
    @State private var confirmsTemporaryCleanup = false
    @State private var showsTemporaryCleanupResult = false
    @State private var temporaryCleanup: HostActionClient.TemporaryFileCleanup?
    @State private var canClearCaches = false
    @State private var confirmsCacheCleanup = false
    @State private var showsCacheCleanupResult = false
    @State private var cacheCleanup: HostActionClient.CacheCleanup?
    @State private var canClearKeychain = false
    @State private var confirmsKeychainCleanup = false
    @State private var showsKeychainCleanupError = false
    @State private var keychainCleanupErrors: [Int32]?
    @State private var folders: HostActionClient.DataManagementFolders?
    @State private var filzaFailed = false

    var body: some View {
        Form {
            Section {
                if canTransfer {
                    Button("Move Private App Group to Shared Documents Folder") { transfer(.toShared) }
                        .disabled(busy)
                    Button("Move Shared App Group Files to Private Documents Folder") { transfer(.toPrivate) }
                        .disabled(busy)
                }
                if canMove {
                    Button("Move Dangling Folders Out of App Group", action: move)
                        .disabled(busy)
                }
                Button("Clean Unused Data Folders", role: .destructive, action: prepare)
                    .disabled(busy)
                if canClearKeychain {
                    Button("Clean Up Keychain", role: .destructive) { confirmsKeychainCleanup = true }
                        .disabled(busy)
                }
                if canClearTemporaryFiles {
                    Button("Clean Temporary Files", role: .destructive) { confirmsTemporaryCleanup = true }
                        .disabled(busy)
                }
                if canClearCaches {
                    Button("Clean Caches", role: .destructive) { confirmsCacheCleanup = true }
                        .disabled(busy)
                }
                if busy {
                    ProgressView()
                        .accessibilityLabel("Processing Data Folders")
                }
            }
            if canClearIconCache {
                Section {
                    Button("Clear Icon Cache", action: clearIconCache)
                        .disabled(busy)
                }
            }
            if let folders, !folders.paths.isEmpty {
                Section {
                    ForEach(HostActionClient.DataManagementFolder.allCases, id: \.self) { folder in
                        if let path = folders.paths[folder] {
                            HStack(spacing: 10) {
                                Text(folderTitle(folder))
                                Spacer()
                                if folders.canOpenFilza {
                                    Button("Filza") {
                                        filzaFailed = !HostActionClient().openDataManagementFolderInFilza(folder)
                                    }
                                    .buttonStyle(.bordered)
                                    .accessibilityIdentifier("open-data-folder-\(folder.rawValue)")
                                }
                                Button {
                                    UIPasteboard.general.string = path
                                } label: {
                                    Image(systemName: "doc.on.doc")
                                }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Copy Path")
                                .accessibilityIdentifier("copy-data-folder-\(folder.rawValue)")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Data Management")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let actions = HostActionClient()
            canMove = actions.canMoveDanglingFolders
            canTransfer = actions.canTransferAppGroup
            canClearIconCache = actions.canClearIconCache
            canClearTemporaryFiles = actions.canClearTemporaryFiles
            canClearCaches = actions.canClearCaches
            canClearKeychain = actions.canClearKeychain
            folders = actions.dataManagementFolders()
        }
        .alert("Clean Up Keychain", isPresented: $confirmsKeychainCleanup) {
            Button("Delete", role: .destructive, action: clearKeychain)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Delete Keychain items that LiveContainer can access, including synced items? This may sign you out of some accounts.")
        }
        .alert("Couldn’t Finish Keychain Cleanup", isPresented: $showsKeychainCleanupError) {
            Button("OK", role: .cancel) {}
        } message: {
            if let keychainCleanupErrors {
                let codes = keychainCleanupErrors.map(String.init).joined(separator: ", ")
                Text("Some Keychain items could not be deleted. Security error codes \(codes).")
            } else {
                Text("This LiveContainer Host could not start Keychain cleanup.")
            }
        }
        .alert("Couldn’t Open Filza", isPresented: $filzaFailed) {
            Button("OK", role: .cancel) {}
        }
        .alert("Clean Caches", isPresented: $confirmsCacheCleanup) {
            Button("Delete", role: .destructive, action: clearCaches)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Do you want to clear the cache?")
        }
        .alert("Clean Caches", isPresented: $showsCacheCleanupResult) {
            Button("OK", role: .cancel) {}
        } message: {
            if let cacheCleanup {
                if cacheCleanup.incomplete {
                    Text("Cleared \(cacheCleanup.cleaned) cache folders. Some caches could not be cleared.")
                } else if cacheCleanup.cleaned == 0 {
                    Text("No caches to clean.")
                } else {
                    Text("Caches cleared.")
                }
            } else {
                Text("The Host couldn’t access the cache folders.")
            }
        }
        .alert("Clean Temporary Files", isPresented: $confirmsTemporaryCleanup) {
            Button("Delete", role: .destructive, action: clearTemporaryFiles)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Do you want to delete temporary files?")
        }
        .alert("Clean Temporary Files", isPresented: $showsTemporaryCleanupResult) {
            Button("OK", role: .cancel) {}
        } message: {
            if let temporaryCleanup {
                if temporaryCleanup.incomplete {
                    Text("Removed \(temporaryCleanup.removed) items. Some temporary files could not be removed.")
                } else if temporaryCleanup.removed == 0 {
                    Text("No temporary files to remove.")
                } else {
                    Text("Temporary files removed.")
                }
            } else {
                Text("The Host couldn’t access its temporary directory.")
            }
        }
        .alert("Couldn’t Clear All Icon Caches", isPresented: $iconCacheCleanupFailed) {
            Button("OK", role: .cancel) {}
        }
        .alert("Clean Unused Data Folders", isPresented: Binding(
            get: { review != nil },
            set: { if !$0 { review = nil } }
        ), presenting: review) { preview in
            if preview.count > 0 {
                Button("Delete", role: .destructive) { clean(preview) }
            }
            Button(preview.count > 0 ? "Cancel" : "OK", role: .cancel) {}
        } message: { preview in
            if preview.count == 0 {
                Text("No unused data folders to clean.")
            } else {
                Text("Delete \(preview.count) unused data folders and their Keychain items?")
            }
        }
        .alert("Couldn’t Verify Unused Data", isPresented: $error) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Host couldn’t verify the data folders. Review them again before deleting.")
        }
        .alert(outcome?.incomplete == true ? "Cleanup Incomplete" : "Cleanup Complete", isPresented: Binding(
            get: { outcome != nil },
            set: { if !$0 { outcome = nil } }
        ), presenting: outcome) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            if result.incomplete {
                Text("\(result.removed) folders were removed. Some folders or Keychain items could not be cleared.")
            } else {
                Text("\(result.removed) unused data folders were removed.")
            }
        }
        .alert("App Group Transfer", isPresented: Binding(
            get: { transferResult != nil },
            set: { if !$0 { transferResult = nil } }
        ), presenting: transferResult) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            switch result {
            case .destinationNotEmpty:
                Text("The destination App Group folder contains files. Move them out first and try again.")
            case .complete(let moved):
                Text("Moved \(moved) App Group items.")
            case .incomplete(let moved, let remaining):
                Text("Moved \(moved) App Group items. \(remaining) items remain in the source folder.")
            }
        }
        .alert("Couldn’t Transfer App Group Files", isPresented: $transferFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Host couldn’t verify access to both App Group folders.")
        }
        .alert("Couldn’t Move Dangling Folders", isPresented: $moveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Host couldn’t verify the shared storage or is updating apps or tweaks.")
        }
        .alert(migration?.skipped == 0 ? "Move Complete" : "Move Incomplete", isPresented: Binding(
            get: { migration != nil },
            set: { if !$0 { migration = nil } }
        ), presenting: migration) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            if result.skipped == 0 {
                Text("Moved \(result.dataMoved) data items and \(result.tweaksMoved) tweak items into private storage.")
            } else {
                Text("Moved \(result.dataMoved) data items and \(result.tweaksMoved) tweak items. \(result.skipped) items remain in the App Group.")
            }
        }
    }

    private func folderTitle(_ folder: HostActionClient.DataManagementFolder) -> LocalizedStringKey {
        switch folder {
        case .privateDocuments: return "Private Container"
        case .appGroup: return "App Group Container"
        case .hostBundle: return "LiveContainer Bundle"
        }
    }

    private func clearIconCache() {
        busy = true
        Task {
            let complete = await Task.detached(priority: .userInitiated) {
                HostActionClient().clearIconCache()
            }.value
            busy = false
            if complete != nil {
                artworkDidChange()
            }
            iconCacheCleanupFailed = complete != true
        }
    }

    private func clearTemporaryFiles() {
        busy = true
        Task {
            temporaryCleanup = await Task.detached(priority: .userInitiated) {
                HostActionClient().clearTemporaryFiles()
            }.value
            busy = false
            showsTemporaryCleanupResult = true
        }
    }

    private func clearCaches() {
        busy = true
        Task {
            cacheCleanup = await Task.detached(priority: .userInitiated) {
                HostActionClient().clearCaches()
            }.value
            busy = false
            showsCacheCleanupResult = true
        }
    }

    private func clearKeychain() {
        busy = true
        Task {
            keychainCleanupErrors = await Task.detached(priority: .userInitiated) {
                HostActionClient().clearKeychain()
            }.value
            busy = false
            showsKeychainCleanupError = keychainCleanupErrors?.isEmpty != true
        }
    }

    private func prepare() {
        busy = true
        Task {
            let preview = await Task.detached(priority: .userInitiated) {
                HostActionClient().reviewUnusedData()
            }.value
            busy = false
            review = preview
            error = preview == nil
        }
    }

    private func clean(_ preview: HostActionClient.UnusedDataReview) {
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                HostActionClient().cleanUnusedData(preview)
            }.value
            busy = false
            outcome = result
            error = result == nil
        }
    }

    private func move() {
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                HostActionClient().moveDanglingFolders()
            }.value
            busy = false
            migration = result
            moveFailed = result == nil
        }
    }

    private func transfer(_ direction: HostActionClient.AppGroupTransferDirection) {
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                HostActionClient().transferAppGroup(direction)
            }.value
            busy = false
            transferResult = result
            transferFailed = result == nil
        }
    }
}
