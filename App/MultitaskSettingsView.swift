import LCManagerKit
import SwiftUI

struct MultitaskSettingsView: View {
    @State private var settings: HostMultitaskSettings?
    @State private var failed = false
    private let actions = HostActionClient()

    private var supportsNativeWindows: Bool {
        if #available(iOS 16.1, *) {
            return UIApplication.shared.supportsMultipleScenes
        }
        return false
    }

    var body: some View {
        List {
            if let settings {
                Section {
                    if supportsNativeWindows, settings.mode != nil {
                        Picker("Multitasking Mode", selection: Binding(
                            get: { self.settings?.mode ?? .virtualWindow },
                            set: { accept(actions.setMultitaskMode($0)) }
                        )) {
                            Text("Virtual Window").tag(HostMultitaskSettings.Mode.virtualWindow)
                            Text("Native Window").tag(HostMultitaskSettings.Mode.nativeWindow)
                        }
                        .accessibilityIdentifier("host-multitask-mode")
                    }
                    toggle(.autoLaunch, title: "Launch in Multitask Mode by Default")
                    if settings.mode != .nativeWindow {
                        toggle(.maximized, title: "Maximized Multitask Window by Default")
                        if settings[.maximized] == true {
                            toggle(.oneAppOnStage, title: "Single Window Mode")
                        }
                        toggle(.autoEndPiP, title: "Automatically End PiP Mode")
                        toggle(.skipTerminatedScreen, title: "Skip terminated screen")
                        if settings[.skipTerminatedScreen] == true {
                            toggle(.restartTerminatedApp, title: "Restart app automatically after termination")
                        }
                        toggle(.bottomWindowBar, title: "Bottom Window Bar")
                        toggle(.redirectURLToHost, title: "Redirect URL Schemes to Host LiveContainer")
                    }
                }
                if let width = settings.dockWidth {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Dock Width")
                                Spacer()
                                Text("\(Int(width))px")
                                    .foregroundStyle(.secondary)
                                    .font(.caption)
                            }
                            Slider(value: Binding(
                                get: { self.settings?.dockWidth ?? 80 },
                                set: { accept(actions.setMultitaskDockWidth($0)) }
                            ), in: 20...120) {
                                Text("Dock Width")
                            }
                            .tint(.accentColor)
                        }
                        .padding(.vertical, 4)
                        toggle(.hideCollapsedDock, title: "Hide Collapsed Dock")
                    }
                }
            } else {
                Text("Multitask settings are unavailable.")
            }
        }
        .navigationTitle("Multitask")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t Update Setting", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
        .onAppear {
            settings = actions.multitaskSettings()
        }
    }

    @ViewBuilder
    private func toggle(_ setting: HostMultitaskSettings.Toggle, title: LocalizedStringKey) -> some View {
        if settings?[setting] != nil {
            Toggle(title, isOn: Binding(
                get: { settings?[setting] ?? false },
                set: { accept(actions.setMultitaskToggle(setting, enabled: $0)) }
            ))
            .accessibilityIdentifier("host-multitask-\(setting.rawValue)")
        }
    }

    private func accept(_ updated: HostMultitaskSettings?) {
        if let updated {
            settings = updated
        } else {
            settings = actions.multitaskSettings()
            failed = true
        }
    }
}
