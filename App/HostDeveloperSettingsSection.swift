import LCManagerKit
import SwiftUI

struct HostDeveloperSettingsSection: View {
    @Binding var settings: [String: Bool]
    @Binding var failed: Bool
    @State private var tools: HostActionClient.DeveloperToolCapabilities?
    @State private var exporting = false
    @State private var exportResult: HostActionClient.DeveloperExportResult?
    @State private var confirmsSideStoreReset = false
    @State private var resettingSideStore = false
    @State private var sideStoreResetResult: HostActionClient.DeveloperSideStoreResetResult?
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
            if let tools {
                Button("Export Dyld") { export(.exportDyld) }.disabled(exporting)
                Button("Nuke SideStore", role: .destructive) { confirmsSideStoreReset = true }
                    .disabled(!tools.canResetSideStore || resettingSideStore)
                    .alert("Nuke SideStore", isPresented: $confirmsSideStoreReset) {
                        Button("Delete", role: .destructive, action: resetSideStore)
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Delete the Database and Apps folders in SideStore’s shared storage? You’ll need to set up SideStore again.")
                    }
                Button("Export Main Bundle") { export(.exportMainBundle) }.disabled(exporting)
            }
            if settings["canResetSymbolOffsets"] == true {
                Button("Reset Symbol Offsets") { update(host.resetSymbolOffsets()) }
            }
            if let tools {
                Button("Show FLEX Overlay") { failed = !host.showDeveloperFLEX() }.disabled(!tools.canShowFLEX)
            }
        } header: {
            Text("Developer Settings")
        } footer: {
            Text("Place your tweaks into the global “Tweaks” folder and LiveContainer will pick them up.")
        }
        .task { tools = host.developerToolCapabilities() }
        .alert("Export Unavailable",
               isPresented: Binding(get: { exportResult != nil }, set: { if !$0 { exportResult = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            switch exportResult {
            case .exists: Text("A file with this name already exists in LiveContainer’s Documents folder.")
            case .unavailable: Text("The source file or LiveContainer’s Documents folder is unavailable.")
            case .exported, .failed, nil: Text("LiveContainer couldn’t copy the file.")
            }
        }
        .alert("SideStore Reset",
               isPresented: Binding(get: { sideStoreResetResult != nil }, set: { if !$0 { sideStoreResetResult = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            switch sideStoreResetResult {
            case .reset: Text("SideStore’s Database and Apps folders were cleared.")
            case .incomplete: Text("LiveContainer couldn’t finish clearing SideStore. Some data may have been removed.")
            case .unavailable, nil: Text("SideStore’s shared storage is unavailable.")
            }
        }
    }

    private func resetSideStore() {
        resettingSideStore = true
        Task {
            sideStoreResetResult = await Task.detached(priority: .userInitiated) {
                HostActionClient().resetDeveloperSideStore()
            }.value
            resettingSideStore = false
        }
    }

    private func export(_ file: HostActionClient.DeveloperExport) {
        exporting = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                HostActionClient().exportDeveloperFile(file)
            }.value
            exportResult = result == .exported ? nil : result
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
