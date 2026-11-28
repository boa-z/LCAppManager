import LCManagerKit
import SwiftUI

struct HostDeveloperSettingsSection: View {
    @Binding var settings: [String: Bool]
    @Binding var failed: Bool
    private let host = HostActionClient()

    var body: some View {
        Section {
            ForEach(HostDeveloperPreference.allCases, id: \.self) { setting in
                if let current = settings[setting.rawValue] {
                    Toggle(title(for: setting), isOn: Binding(
                        get: { settings[setting.rawValue] ?? current },
                        set: { enabled in update(host.setDeveloperPreference(setting, enabled: enabled)) }
                    ))
                    .accessibilityIdentifier("host-developer-\(setting.rawValue)")
                }
            }
            if settings["canResetSymbolOffsets"] == true {
                Button("Reset Symbol Offsets") { update(host.resetSymbolOffsets()) }
            }
        } header: {
            Text("Developer Settings")
        } footer: {
            Text("Place your tweaks into the global “Tweaks” folder and LiveContainer will pick them up.")
        }
    }

    private func update(_ updated: [String: Bool]?) {
        if let updated {
            settings = updated
        } else {
            failed = true
        }
    }

    private func title(for setting: HostDeveloperPreference) -> LocalizedStringKey {
        switch setting {
        case .loadTweaksToSelf: "Load Tweaks to LiveContainer Itself"
        case .ignoreJITOnLaunch: "Ignore JIT on Launching App"
        case .keepSelectedWhenQuit: "Keep Selected App when Quit"
        case .waitForDebugger: "Wait For Debugger"
        case .sharePrivateDataWithLiveProcess: "Allow Private Data access from LiveProcess"
        case .disableLiveProcessWatchdog: "Disable LiveProcess watchdog termination"
        }
    }
}
