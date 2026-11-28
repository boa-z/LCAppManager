import LCManagerKit
import SwiftUI

struct SettingsView: View {
    let host: any LCHostClient
    @Binding var values: [String: Bool]?
    let switchMode: () -> Void
    let artworkDidChange: () -> Void
    @State private var hostInfo: HostInfo?
    @State private var hasMultitaskSettings = false
    @State private var hasDataManagement = false
    @State private var showsDiagnostics = false
    @State private var failed = false
    private let actions = HostActionClient()

    var body: some View {
        NavigationView {
            Form {
                if hasMultitaskSettings {
                    Section {
                        NavigationLink("Multitask") {
                            MultitaskSettingsView()
                        }
                    }
                }
                if values != nil {
                    if values?[HostPreference.dynamicColors.rawValue] != nil {
                        Section {
                            preference(.dynamicColors, title: "Dynamic Colors")
                            if #available(iOS 18.0, *), values?[HostPreference.darkModeIcon.rawValue] != nil {
                                preference(.darkModeIcon, title: "Dark App Icons")
                            }
                        } header: {
                            Text("Interface")
                        } footer: {
                            Text("Use app icon colors in the app list.")
                        }
                    }
                    Section("Miscellaneous") {
                        preference(.frameShortcutIcons, title: "Frame Shortcut Icons")
                    }
                    if values?[HostPreference.strictHiding.rawValue] != nil {
                        Section {
                            preference(.strictHiding, title: "Strict Hiding")
                        } footer: {
                            Text("Hide the Hidden Apps section until you authenticate.")
                        }
                    }
                    Section {
                        preference(.switchWithoutAsking, title: "Switch Apps Without Asking")
                    } footer: {
                        Text("Switch to another Guest without showing the LiveContainer confirmation.")
                    }
                    Section {
                        preference(.openWebPageWithoutAsking, title: "Open Web Pages Without Asking")
                    } footer: {
                        Text("Allow LiveContainer to open web pages sent by a Guest without asking first.")
                    }
                }
                if hasDataManagement {
                    Section {
                        NavigationLink("Data Management") {
                            DataManagementView(artworkDidChange: artworkDidChange)
                        }
                    }
                }
                Section {
                    Button {
                        showsDiagnostics = true
                    } label: {
                        Label("Host Diagnostics", systemImage: "info.circle")
                    }
                    .disabled(hostInfo == nil)
                } footer: {
                    if values == nil {
                        Text("LiveContainer preferences require a compatible Host.")
                    }
                }
            }
            .navigationTitle("Settings")
            .alert("Couldn’t Update Setting", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
            .sheet(isPresented: $showsDiagnostics) {
                if let hostInfo {
                    HostStatusView(host: hostInfo, switchMode: switchMode)
                }
            }
            .task {
                hasMultitaskSettings = actions.multitaskSettings() != nil
                hasDataManagement = actions.canCleanUnusedData
                hostInfo = await host.hostInfo()
            }
        }
        .navigationViewStyle(.stack)
    }

    private func preference(_ preference: HostPreference, title: LocalizedStringKey) -> some View {
        Toggle(title, isOn: Binding(
            get: { values?[preference.rawValue] ?? false },
            set: { enabled in
                if let updated = actions.setPreference(preference, enabled: enabled) {
                    self.values = updated
                } else {
                    failed = true
                }
            }
        ))
        .accessibilityIdentifier("host-preference-\(preference.rawValue)")
    }
}
