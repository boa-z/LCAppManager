import LCManagerKit
import SwiftUI

struct HostStatusView: View {
    let host: HostInfo
    var inSettingsTab = false
    let switchMode: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section("Capabilities") {
                    DetailField(label: "App list", value: appListStatus)
                    if host.connection == .connected {
                        DetailField(label: "Guest switching", value: HostActionClient().canSwitchGuest ? "Available" : "Unavailable")
                    }
                    if host.connection == .unsupported {
                        Text("Browsing installed apps requires a catalog from LiveContainer that excludes hidden and locked apps.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button(host.connection == .demo ? "Exit Demo Mode" : "Browse Sample Apps") {
                        if !inSettingsTab {
                            dismiss()
                        }
                        switchMode()
                    }
                    .accessibilityIdentifier("switch-demo-mode")
                } footer: {
                    Text("Demo mode uses sample data for this session.")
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
            .navigationTitle(inSettingsTab ? "Settings" : "Host diagnostics")
            .navigationBarTitleDisplayMode(inSettingsTab ? .large : .inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if !inSettingsTab {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func presence(_ found: Bool) -> String {
        found ? "Present" : "Unavailable"
    }

    private var appListStatus: String {
        switch host.connection {
        case .connected: "Read only"
        case .demo: "Demo only"
        case .disconnected, .unsupported: "Unavailable"
        }
    }
}
