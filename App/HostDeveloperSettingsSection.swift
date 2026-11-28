import LCManagerKit
import SwiftUI

struct HostDeveloperSettingsSection: View {
    @Binding var settings: [String: Bool]
    @Binding var failed: Bool
    @State private var canShowFLEX: Bool?
    @State private var exporting = false
    @State private var exportResult: HostActionClient.DeveloperExportResult?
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
            if canShowFLEX != nil {
                Button("Export Dyld") { export(.exportDyld) }.disabled(exporting)
                Button("Export Main Bundle") { export(.exportMainBundle) }.disabled(exporting)
            }
            if settings["canResetSymbolOffsets"] == true {
                Button("Reset Symbol Offsets") { update(host.resetSymbolOffsets()) }
            }
            if let canShowFLEX {
                Button("Show FLEX Overlay") { failed = !host.showDeveloperFLEX() }.disabled(!canShowFLEX)
            }
        } header: {
            Text("Developer Settings")
        } footer: {
            Text("Place your tweaks into the global “Tweaks” folder and LiveContainer will pick them up.")
        }
        .task { canShowFLEX = host.canShowDeveloperFLEX() }
        .alert(exportResult == .exported ? Text("Export Complete") : Text("Export Unavailable"),
               isPresented: Binding(get: { exportResult != nil }, set: { if !$0 { exportResult = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            switch exportResult {
            case .exported: Text("Saved in LiveContainer’s Documents folder.")
            case .exists: Text("A file with this name already exists in LiveContainer’s Documents folder.")
            case .unavailable: Text("The source file or LiveContainer’s Documents folder is unavailable.")
            case .failed, nil: Text("LiveContainer couldn’t copy the file.")
            }
        }
    }

    private func export(_ file: HostActionClient.DeveloperExport) {
        exporting = true
        Task {
            exportResult = await Task.detached(priority: .userInitiated) {
                HostActionClient().exportDeveloperFile(file)
            }.value
            exporting = false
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
