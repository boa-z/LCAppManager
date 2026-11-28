import LCManagerKit
import SwiftUI

struct ContainerDefaultsView: View {
    let app: LCManagedApp
    let container: LCAppContainer
    var panes: [String] = []
    var title: String?
    @State private var page: HostContainerDefaultsPage?
    @State private var error = false
    @State private var revision = 0

    var body: some View {
        Form {
            if let page {
                ForEach(page.groups) { group in
                    Section {
                        ForEach(group.rows) { row in
                            if row.type == .child, let file = row.file {
                                NavigationLink {
                                    ContainerDefaultsView(app: app, container: container, panes: panes + [file], title: row.title)
                                } label: {
                                    Text(row.title)
                                }
                            } else {
                                ContainerDefaultsRow(row: row) { save(row, value: $0) }
                            }
                        }
                    } header: {
                        if !group.header.isEmpty { Text(group.header) }
                    } footer: {
                        if !group.footer.isEmpty { Text(group.footer) }
                    }
                }
                .id(revision)
            }
        }
        .navigationTitle(title ?? "")
        .onAppear(perform: load)
        .alert("Couldn’t Access Container Preferences", isPresented: $error) {
            Button("OK", role: .cancel) {}
        }
    }

    private func load() {
        page = HostActionClient().containerDefaults(for: container, in: app, panes: panes)
        error = page == nil
    }

    private func save(_ row: HostContainerDefaultsPage.Row, value: HostContainerDefaultsPage.Row.Value) {
        if let updated = HostActionClient().containerDefaults(for: container, in: app, panes: panes, editing: row, to: value) {
            page = updated
        } else {
            revision += 1
            error = true
        }
    }
}
