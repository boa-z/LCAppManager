import LCManagerKit
import SwiftUI

struct ContainerDetailView: View {
    let app: LCManagedApp
    let container: LCAppContainer
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var confirmingUnbind = false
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
        .alert("Couldn’t Update Container", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check whether the container is in use or the app settings changed.")
        }
    }

    private func setDefault() {
        update { [app, container] in HostActionClient().setDefaultContainer(container, for: app) }
    }

    private func unbind() {
        update { [app, container] in HostActionClient().unbindContainer(container, from: app) }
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
