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
    @State private var cleanupPending = false
    @State private var failed = false

    var body: some View {
        Form {
            Section("Container") {
                DetailField(label: "Name", value: container.name)
                DetailField(label: "Folder", value: container.id)
                if container.id == app.defaultContainerID {
                    Label("Default Container", systemImage: "checkmark.circle")
                } else {
                    Button("Set as Default", action: setDefault)
                }
            }
            Section {
                Button("Unbind Container", role: .destructive) { confirmingUnbind = true }
                if container.isExternal != true && HostActionClient().canDeleteLocalContainers {
                    Button("Remove Container", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(container.name)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(saving)
        .confirmationDialog("Unbind Container?", isPresented: $confirmingUnbind, titleVisibility: .visible) {
            Button("Unbind", role: .destructive, action: unbind)
        } message: {
            Text("The data folder stays on this LiveContainer installation.")
        }
        .alert("Remove Container?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the local data folder for \(container.name).")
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
    }

    private func setDefault() {
        update { [app, container] in HostActionClient().setDefaultContainer(container, for: app) }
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
