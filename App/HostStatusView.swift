import LCManagerKit
import SwiftUI

struct HostStatusView: View {
    let host: HostInfo
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section("Capabilities") {
                    DetailField(label: "App list", value: host.capabilities.contains(.listApps) ? "Demo only" : "Unavailable")
                }
                if let diagnostics = host.diagnostics {
                    Section("Runtime hints") {
                        DetailField(label: "LC_HOME_PATH", value: presence(diagnostics.hasHomeHint))
                        DetailField(label: "lcUserDefaults", value: presence(diagnostics.hasDefaultsSelector))
                        DetailField(label: "lcSharedDefaults", value: presence(diagnostics.hasSharedDefaultsSelector))
                        DetailField(label: "lcAppGroupPath", value: presence(diagnostics.hasGroupPathSelector))
                    }
                    Section("Storage candidates") {
                        DetailField(label: "Private", value: diagnostics.privateRoot.rawValue)
                        DetailField(label: "Shared", value: diagnostics.sharedRoot.rawValue)
                    }
                }
            }
            .navigationTitle("Host diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func presence(_ found: Bool) -> String {
        found ? "Present" : "Unavailable"
    }
}
