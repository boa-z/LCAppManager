import LCManagerKit
import SwiftUI

struct SettingsView: View {
    let host: any LCHostClient
    let isSecondaryHost: Bool
    @Binding var values: [String: Bool]?
    @Binding var storeSigningResult: HostActionClient.StoreCertificateResult?
    let switchMode: () -> Void
    let artworkDidChange: () -> Void
    @State private var hostInfo: HostInfo?
    @State private var hostVersion: String?
    @State private var developerSettings: [String: Bool]?
    @State private var hasMultitaskSettings = false
    @State private var hasDataManagement = false
    @State private var hasStorageManagement = false
    @State private var signing: HostSigningStatus?
    @State private var multipleInstances: HostMultipleInstances?
    @State private var jitSettings: HostJITSettings?
    @State private var canClearNotifications = false
    @State private var emulator: HostEmulatorPreference?
    @State private var launcher: (enabled: Bool, canEnable: Bool)?
    @State private var confirmsOriginalLauncher = false
    @State private var showsDiagnostics = false
    @State private var failed = false
    private let actions = HostActionClient()

    var body: some View {
        SigningSettingsSection(status: $signing, storeCallback: $storeSigningResult, content: settingsNavigation)
    }

    private func settingsNavigation(signingSection: SigningSettingsRows) -> some View {
        NavigationView {
            Form {
                if !isSecondaryHost {
                    signingSection
                }
                if let multipleInstances {
                    Section {
                        if multipleInstances.primary {
                            NavigationLink("Multiple LiveContainers") {
                                MultipleLiveContainersView(settings: multipleInstances)
                            }
                        } else {
                            NavigationLink("This is the second LiveContainer") {
                                MultipleLiveContainersView(settings: multipleInstances)
                            }
                            .disabled(true)
                            NavigationLink("JITLess Diagnose") { SigningDiagnosticsView() }
                        }
                    } footer: {
                        Text("By installing multiple LiveContainers, and converting apps to Shared Apps, you can open one app between all LiveContainers with most of its data and settings.")
                    }
                }
                if hasMultitaskSettings {
                    Section {
                        NavigationLink("Multitask") { MultitaskSettingsView() }
                    } footer: {
                        Text("Multitask Mode allows you to open multiple apps at the same time. Convert your apps to Shared Apps to use them in this mode.")
                    }
                }
                if let settings = Binding($jitSettings) {
                    JITSettingsSection(settings: settings, failed: $failed)
                }
                EmulatorPickerSection(setting: $emulator)
                if values != nil {
                    if values?[HostPreference.dynamicColors.rawValue] != nil {
                        Section {
                            preference(.dynamicColors, title: "Dynamic colors")
                            if #available(iOS 18.0, *), values?[HostPreference.darkModeIcon.rawValue] != nil {
                                preference(.darkModeIcon, title: "Dark Mode Icon")
                            }
                        } header: {
                            Text("Interface")
                        } footer: {
                            Text("Enable dynamic colors for app boxes")
                        }
                    }
                    Section {
                        preference(.frameShortcutIcons, title: "Frame Shortcut Icon")
                    } header: {
                        Text("Miscellaneous")
                    } footer: {
                        Text("Frame shortcut icons with LiveContainer icon.")
                    }
                    Section {
                        preference(.switchWithoutAsking, title: "Switch App Without Asking")
                    } footer: {
                        Text("By default, LiveContainer asks you before switching app. Enable this to switch app immediately. Any unsaved data will be lost.")
                    }
                    Section {
                        preference(.openWebPageWithoutAsking, title: "Always Open URL in Current App")
                    } footer: {
                        Text("By default, LiveContainer asks you how to open a URL. Enable this to automatically open URL in current app.")
                    }
                    if values?["canEditStrictHiding"] == true, values?[HostPreference.strictHiding.rawValue] != nil {
                        Section {
                            preference(.strictHiding, title: "Strict Hiding")
                        } footer: {
                            Text("Hide the Hidden Apps section until you authenticate.")
                        }
                    }
                    if values?[HostPreference.dontSignNewApps.rawValue] != nil {
                        Section {
                            preference(.dontSignNewApps, title: "Don’t Sign New Apps")
                        } footer: {
                            Text("LiveContainer will not sign new apps until this option is off. When this option is on the app installed will remain unsigned.")
                        }
                    }
                }
                if canClearNotifications {
                    Section {
                        Button("Clear Notifications") { failed = !actions.clearHostNotifications() }
                    }
                }
                if (hasStorageManagement && !isSecondaryHost) || hasDataManagement {
                    Section {
                        if hasStorageManagement && !isSecondaryHost {
                            NavigationLink("Storage Management") { StorageManagementView() }
                        }
                        if hasDataManagement {
                            NavigationLink("Data Management") {
                                DataManagementView(artworkDidChange: artworkDidChange)
                            }
                        }
                    }
                }
                if hostInfo?.connection == .connected {
                    HostAboutSection(version: hostVersion) {
                        developerSettings = actions.developerSettings()
                        failed = developerSettings == nil
                    }
                    if let settings = Binding($developerSettings) {
                        HostDeveloperSettingsSection(settings: settings, failed: $failed)
                    }
                }
                Section {
                    Button {
                        showsDiagnostics = true
                    } label: {
                        Label("Host Diagnostics", systemImage: "info.circle")
                    }
                    .disabled(hostInfo == nil)
                    .accessibilityIdentifier("settings-host-diagnostics")
                    if let launcher {
                        if launcher.canEnable || launcher.enabled {
                            Toggle("Open LCAppManager by Default", isOn: Binding(
                                get: { self.launcher?.enabled ?? false },
                                set: { enabled in
                                    failed = !actions.setDefaultLauncher(enabled)
                                    self.launcher = actions.launcherSettings()
                                }
                            ))
                            .accessibilityIdentifier("host-default-launcher")
                        }
                        Button("Open Original LiveContainer") { confirmsOriginalLauncher = true }
                    }
                } header: {
                    Text("LCAppManager")
                } footer: {
                    if launcher != nil {
                        Text("Open the original interface once, or turn off the default to restore it on future launches.")
                    } else if values == nil {
                        Text("LiveContainer preferences require a compatible Host.")
                    }
                }
            }
            .navigationTitle("Settings")
            .alert("Couldn’t Update Setting", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
            .alert("Open Original LiveContainer?", isPresented: $confirmsOriginalLauncher) {
                Button("Open Original LiveContainer") { failed = !actions.openOriginalLauncher() }
                Button("Cancel", role: .cancel) {}
            }
            .sheet(isPresented: $showsDiagnostics) {
                if let hostInfo {
                    HostStatusView(host: hostInfo, switchMode: switchMode)
                }
            }
            .task {
                launcher = actions.launcherSettings()
                hasMultitaskSettings = actions.multitaskSettings() != nil
                hasDataManagement = actions.canCleanUnusedData
                hasStorageManagement = actions.canReadStorage
                signing = actions.signingStatus()
                multipleInstances = actions.multipleInstances()
                jitSettings = actions.jitSettings()
                canClearNotifications = actions.canClearHostNotifications()
                emulator = actions.emulatorPreference()
                hostInfo = await host.hostInfo()
                hostVersion = actions.hostVersion()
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
