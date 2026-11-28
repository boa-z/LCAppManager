import LCManagerKit
import SwiftUI

struct ContainerDetailView: View {
    let app: LCManagedApp
    let container: LCAppContainer
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var confirmingUnbind = false
    @State private var confirmingDelete = false
    @State private var confirmingClearData = false
    @State private var dataCleared = false
    @State private var dataCleanupIncomplete = false
    @State private var cleanupPending = false
    @State private var failed = false
    @State private var failedOpenDataFolder = false
    @State private var original: HostContainerPreferences?
    @State private var draft = HostContainerPreferences(name: "", isolateAppGroup: false, spoofIdentifierForVendor: false)
    @State private var vendorID = ""

    var body: some View {
        Form {
            Section("Container") {
                if original != nil {
                    TextField("Name", text: $draft.name)
                        .accessibilityIdentifier("container-settings-name")
                        .submitLabel(.done)
                        .onSubmit(savePreferences)
                } else {
                    DetailField(label: "Name", value: container.name)
                }
                DetailField(label: "Folder", value: container.id)
                if original != nil {
                    Toggle("Isolate App Group", isOn: $draft.isolateAppGroup)
                        .accessibilityIdentifier("container-isolate-app-group")
                }
                if container.id == app.defaultContainerID {
                    Label("Default Container", systemImage: "checkmark.circle")
                } else {
                    Button("Set as Default", action: setDefault)
                }
            }
            if let original {
                Section {
                    Toggle("Override Identifier for Vendor (IDFV)", isOn: $draft.spoofIdentifierForVendor)
                        .accessibilityIdentifier("container-spoof-idfv")
                    if draft.spoofIdentifierForVendor {
                        TextField("UUID (Auto)", text: $vendorID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("container-idfv")
                            .submitLabel(.done)
                            .onSubmit(savePreferences)
                    }
                    Button("Save Container Settings", action: savePreferences)
                        .disabled(preferencesToSave == nil || preferencesToSave == original)
                }
            }
            Section {
                OpenDataFolderButton(app: app, container: container, failed: $failedOpenDataFolder)
                Button("Unbind Container", role: .destructive) { confirmingUnbind = true }
                if container.isExternal != true && HostActionClient().canClearLocalContainerData {
                    Button("Delete Data", role: .destructive) { confirmingClearData = true }
                }
                if container.isExternal != true && HostActionClient().canDeleteLocalContainers {
                    Button("Remove Container", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(original?.name ?? container.name)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(saving)
        .task { await loadPreferences() }
        .confirmationDialog("Unbind Container?", isPresented: $confirmingUnbind, titleVisibility: .visible) {
            Button("Unbind", role: .destructive, action: unbind)
        } message: {
            if container.isExternal == true {
                Text("The external data folder and its contents stay where they are.")
            } else {
                Text("The data folder stays on this LiveContainer installation.")
            }
        }
        .alert("Remove Container?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the local data folder for \(container.name).")
        }
        .alert("Delete Data?", isPresented: $confirmingClearData) {
            Button("Delete", role: .destructive, action: clearData)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes app data in \(original?.name ?? container.name). The container, its settings, and its Keychain entries are kept.")
        }
        .alert("Container Data Cleared", isPresented: $dataCleared) {
            Button("OK", role: .cancel) {}
        }
        .alert("Data Cleanup Incomplete", isPresented: $dataCleanupIncomplete) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The container is still bound to this app. Some files may have been removed.")
        }
        .alert("Container Cleanup Incomplete", isPresented: $cleanupPending) {
            Button("OK", action: closeAndReload)
        } message: {
            Text("The app binding was removed. Some data may still remain in Host storage.")
        }
        .alert("Couldn’t Update Container", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer couldn’t verify that the container is available for this change.")
        }
        .alert("Couldn’t Open Data Folder", isPresented: $failedOpenDataFolder) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the selected container still exists and Files is available.")
        }
    }

    private func setDefault() {
        update { [app, container] in HostActionClient().setDefaultContainer(container, for: app) }
    }

    private var preferencesToSave: HostContainerPreferences? {
        guard !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              draft.name.utf16.count <= 1024 else { return nil }
        var value = draft
        if draft.spoofIdentifierForVendor && !vendorID.isEmpty {
            guard let parsedID = UUID(uuidString: vendorID) else { return nil }
            value.spoofedIdentifierForVendor = parsedID
        }
        return value
    }

    private func loadPreferences() async {
        let client = HostActionClient()
        guard client.canEditContainerPreferences else { return }
        let loaded = await Task.detached(priority: .userInitiated) { [app, container] in
            client.containerPreferences(for: container, in: app)
        }.value
        if let loaded { showPreferences(loaded) }
    }

    private func savePreferences() {
        guard let original, let preferencesToSave, preferencesToSave != original, !saving else { return }
        saving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated) { [app, container] in
                HostActionClient().saveContainerPreferences(preferencesToSave, expected: original, for: container, in: app)
            }.value
            if let saved { showPreferences(saved) }
            await reload()
            saving = false
            failed = saved == nil
        }
    }

    private func showPreferences(_ preferences: HostContainerPreferences) {
        original = preferences
        draft = preferences
        vendorID = preferences.spoofedIdentifierForVendor?.uuidString ?? ""
    }

    private func unbind() {
        update { [app, container] in HostActionClient().unbindContainer(container, from: app) }
    }

    private func delete() {
        saving = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { [app, container] in
                HostActionClient().deleteContainer(container, from: app)
            }.value
            switch result {
            case .deleted:
                dismiss()
                await reload()
            case .cleanupPending:
                cleanupPending = true
            case .refused:
                await reload()
                failed = true
            }
            saving = false
        }
    }

    private func clearData() {
        saving = true
        Task {
            let result = await Task.detached(priority: .userInitiated) { [app, container] in
                HostActionClient().clearContainerData(container, in: app)
            }.value
            saving = false
            switch result {
            case .deleted: dataCleared = true
            case .cleanupPending: dataCleanupIncomplete = true
            case .refused: failed = true
            }
        }
    }

    private func closeAndReload() {
        dismiss()
        Task { await reload() }
    }

    private func update(_ operation: @escaping @Sendable () -> Bool) {
        saving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated, operation: operation).value
            if saved { dismiss() }
            await reload()
            saving = false
            failed = !saved
        }
    }
}
