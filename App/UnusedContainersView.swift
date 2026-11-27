import LCManagerKit
import SwiftUI

struct UnusedContainersView: View {
    let app: LCManagedApp
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var containers: [LCAppContainer]?
    @State private var selected: Set<String> = []
    @State private var loading = true
    @State private var saving = false
    @State private var saveFailed = false

    var body: some View {
        NavigationView {
            List(selection: $selected) {
                if let containers, !containers.isEmpty {
                    ForEach(containers) { container in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(container.name)
                            Text(container.id)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .tag(container.id)
                    }
                } else if loading {
                    ProgressView("Finding Containers…")
                } else if containers == nil {
                    Text("LiveContainer couldn’t verify available containers.")
                } else {
                    Text("No unused containers for this app.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Select Unused Containers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: bind)
                        .disabled(saving || loading || selected.isEmpty || selected.count + app.containers.count > 128)
                }
            }
            .task { await load() }
            .alert("Couldn’t Bind Containers", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check whether the containers are still available and have distinct Keychain groups.")
            }
        }
        .navigationViewStyle(.stack)
        .interactiveDismissDisabled(saving)
    }

    private func load() async {
        loading = true
        let options = await Task.detached(priority: .userInitiated) { [app] in
            HostActionClient().unusedContainers(for: app)
        }.value
        containers = options
        selected.formIntersection(options?.map(\.id) ?? [])
        loading = false
    }

    private func bind() {
        let identifiers = containers?.filter { selected.contains($0.id) }.map(\.id) ?? []
        saving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated) { [app] in
                HostActionClient().bindContainers(identifiers, to: app)
            }.value
            await reload()
            if saved {
                dismiss()
            } else {
                await load()
                saveFailed = true
            }
            saving = false
        }
    }
}
