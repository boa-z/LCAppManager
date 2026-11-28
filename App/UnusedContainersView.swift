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
                        VStack(alignment: .leading) {
                            Text(container.name)
                            Text("\(container.id) - \(ownerLabel(for: container))")
                                .font(.footnote)
                                .foregroundStyle(.gray)
                        }
                        .tag(container.id)
                    }
                } else if loading {
                    ProgressView("Finding Containers…")
                } else if containers == nil {
                    Text("LiveContainer couldn’t verify available containers.")
                } else {
                    Text("No unused data folders.")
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
                    if !selected.isEmpty {
                        Button("Done", action: bind)
                            .disabled(saving || loading || selected.count + app.containers.count > 128)
                    }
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

    private func ownerLabel(for container: LCAppContainer) -> Text {
        if container.ownerUnknown == true { return Text("Unknown app") }
        return Text(verbatim: container.previousOwner ?? app.bundleIdentifier)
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
