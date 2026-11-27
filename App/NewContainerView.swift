import LCManagerKit
import SwiftUI

struct NewContainerView: View {
    let app: LCManagedApp
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        NavigationView {
            Form {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("container-name")
                if failed {
                    Text("LiveContainer couldn’t create the container. Check the current bindings and available storage.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Create Data Container")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create)
                        .disabled(saving || name.utf16.count > 1024 ||
                                  name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(saving)
    }

    private func create() {
        let value = name
        saving = true
        Task {
            let created = await Task.detached(priority: .userInitiated) { [app] in
                HostActionClient().createContainer(named: value, for: app)
            }.value
            await reload()
            saving = false
            failed = !created
            if created { dismiss() }
        }
    }
}
