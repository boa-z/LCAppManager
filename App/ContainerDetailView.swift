import LCManagerKit
import SwiftUI

struct ContainerDetailView: View {
    let app: LCManagedApp
    let container: LCAppContainer
    let reload: () async -> Void
    let defaultContainerDidChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var confirmingDelete = false
    @State private var confirmingClearData = false
    @State private var confirmingClearKeychain = false
    @State private var keychainCleanupFailed = false
    @State private var dataCleanupIncomplete = false
    @State private var cleanupPending = false
    @State private var failed = false
    @State private var failedOpenDataFolder = false
    @State private var original: HostContainerPreferences?
    @State private var name = ""
    @State private var isolateAppGroup = false
    @State private var spoofIdentifierForVendor = false
    @State private var vendorID = ""
    @State private var invalidIDFV = false
    @State private var didSetDefault = false
    @State private var hasContainerDefaults = false
    @State private var loadingContainer = true
    private var usesExternalDetails: Bool {
        container.isExternal == true && HostActionClient().canManageExternalContainerDetails
    }

    var body: some View {
        Form {
            if usesExternalDetails && loadingContainer {
                Text("Resolving container bookmark...")
            } else if usesExternalDetails && (original?.externalUnavailable == true || original == nil) {
                Section {
                    Text("This container is not available at this moment")
                }
                if original?.externalUnavailable == true && original?.inUse != true {
                    Section {
                        Button("Remove Container", role: .destructive) { confirmingDelete = true }
                    }
                }
            } else {
                availableSettings
            }
        }
        .navigationTitle(original?.name ?? container.name)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(saving)
        .task {
            await loadPreferences()
            if original?.externalUnavailable != true {
                hasContainerDefaults = HostActionClient().hasContainerDefaults(for: container, in: app)
            }
            loadingContainer = false
        }
        .alert("Remove Container", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Do you want to remove this container?")
        }
        .alert("Delete Data", isPresented: $confirmingClearData) {
            Button("Delete", role: .destructive, action: clearData)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Do you want to delete all data of this container?")
        }
        .alert("Clean Up Keychain", isPresented: $confirmingClearKeychain) {
            Button("Delete", role: .destructive, action: clearKeychain)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Do you want to remove the keychain of this container?")
        }
        .alert("Couldn’t Clean Up Keychain", isPresented: $keychainCleanupFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer couldn’t complete cleanup. Check that the container is still bound and is idle before trying again.")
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
        .alert("Invalid IDFV", isPresented: $invalidIDFV) {
            Button("OK", role: .cancel) {}
        }
    }

    private var availableSettings: some View {
        Group {
            Section {
                if original != nil {
                    HStack {
                        Text("Container Name")
                        Spacer()
                        TextField("Container Name", text: $name)
                            .multilineTextAlignment(.trailing)
                            .accessibilityIdentifier("container-settings-name")
                            .onSubmit { savePreference(\.name, value: name) }
                    }
                } else {
                    informationRow("Container Name", value: container.name)
                }
                informationRow("Container Folder Name", value: container.id)
                if original != nil {
                    Toggle("Isolate App Group", isOn: $isolateAppGroup)
                        .accessibilityIdentifier("container-isolate-app-group")
                        .onChange(of: isolateAppGroup) { savePreference(\.isolateAppGroup, value: $0) }
                }
                if hasContainerDefaults {
                    NavigationLink {
                        ContainerDefaultsView(app: app, container: container)
                    } label: {
                        Text("Container Preferences")
                    }
                }
                if didSetDefault || container.id == app.defaultContainerID {
                    Text("This is the default container").foregroundStyle(.gray)
                } else {
                    Button("Set As Default Container", action: setDefault)
                }
            } footer: {
                Text("LiveContainer will use the default container when none is specified.")
            }
            if original != nil {
                Section {
                    Toggle("Spoof identifierForVendor", isOn: $spoofIdentifierForVendor)
                        .accessibilityIdentifier("container-spoof-idfv")
                        .onChange(of: spoofIdentifierForVendor) { savePreference(\.spoofIdentifierForVendor, value: $0) }
                    if spoofIdentifierForVendor {
                        HStack {
                            Text("UUID")
                            TextField("Auto", text: $vendorID)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("container-idfv")
                                .onSubmit(saveIDFV)
                        }
                    }
                }
            }
            Section {
                if original?.inUse == true {
                    Text("This container is currently in use").foregroundStyle(.gray)
                } else {
                    OpenDataFolderButton(app: app, container: container, failed: $failedOpenDataFolder, showsIcon: false)
                    if app.id.scope == .private || container.isExternal == true {
                        Button("Unbind From App", action: unbind)
                    }
                    if usesExternalDetails || (container.isExternal != true && HostActionClient().canClearLocalContainerData) {
                        Button("Delete Data", role: .destructive) { confirmingClearData = true }
                    }
                    if HostActionClient().canClearContainerKeychain {
                        Button("Clean Up Keychain", role: .destructive) { confirmingClearKeychain = true }
                    }
                    if container.isExternal != true && HostActionClient().canDeleteLocalContainers {
                        Button("Remove Container", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
        }
    }

    private func informationRow(_ title: LocalizedStringKey, value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.gray)
        }
    }

    private func setDefault() {
        update(dismissOnSuccess: false) { [app, container] in
            HostActionClient().setDefaultContainer(container, for: app)
        }
    }

    private func saveIDFV() {
        guard let id = UUID(uuidString: vendorID) else {
            invalidIDFV = true
            return
        }
        savePreference(\.spoofedIdentifierForVendor, value: id)
    }

    private func loadPreferences() async {
        let client = HostActionClient()
        guard client.canEditContainerPreferences else { return }
        let loaded = await Task.detached(priority: .userInitiated) { [app, container] in
            client.containerPreferences(for: container, in: app)
        }.value
        if let loaded { showPreferences(loaded) }
    }

    private func savePreference<Value: Equatable>(_ key: WritableKeyPath<HostContainerPreferences, Value>, value: Value) {
        guard let original, original[keyPath: key] != value, !saving else { return }
        var draft = original
        draft[keyPath: key] = value
        let updated = draft
        saving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated) { [app, container] in
                HostActionClient().saveContainerPreferences(updated, expected: original, for: container, in: app)
            }.value
            let preferences = saved ?? original
            showPreferences(preferences, updateName: key == \HostContainerPreferences.name,
                            updateVendorID: key == \HostContainerPreferences.spoofedIdentifierForVendor ||
                                preferences.spoofedIdentifierForVendor != original.spoofedIdentifierForVendor)
            await reload()
            saving = false
            failed = saved == nil
        }
    }

    private func showPreferences(_ preferences: HostContainerPreferences, updateName: Bool = true, updateVendorID: Bool = true) {
        original = preferences
        isolateAppGroup = preferences.isolateAppGroup
        spoofIdentifierForVendor = preferences.spoofIdentifierForVendor
        if updateName { name = preferences.name }
        if updateVendorID { vendorID = preferences.spoofedIdentifierForVendor?.uuidString ?? "" }
    }

    private func unbind() {
        update { [app, container] in HostActionClient().unbindContainer(container, from: app) }
    }

    private func delete() {
        if container.isExternal == true {
            update { [app, container] in HostActionClient().removeUnavailableExternalContainer(container, from: app) }
            return
        }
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
            case .deleted: break
            case .cleanupPending: dataCleanupIncomplete = true
            case .refused: failed = true
            }
        }
    }

    private func clearKeychain() {
        saving = true
        Task {
            let cleared = await Task.detached(priority: .userInitiated) { [app, container] in
                HostActionClient().clearContainerKeychain(container, in: app)
            }.value
            saving = false
            keychainCleanupFailed = !cleared
        }
    }

    private func closeAndReload() {
        dismiss()
        Task { await reload() }
    }

    private func update(dismissOnSuccess: Bool = true, _ operation: @escaping @Sendable () -> Bool) {
        saving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated, operation: operation).value
            if saved {
                if dismissOnSuccess { dismiss() }
                else {
                    didSetDefault = true
                    defaultContainerDidChange()
                }
            }
            await reload()
            saving = false
            failed = !saved
        }
    }
}
