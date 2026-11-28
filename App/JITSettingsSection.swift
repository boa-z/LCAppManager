import LCManagerKit
import SwiftUI

struct JITSettingsSection: View {
    @Binding var settings: HostJITSettings
    @Binding var failed: Bool
    private let actions = HostActionClient()

    var body: some View {
        Section {
            if settings.backend == HostJITSettings.Backend.sideJITServer.rawValue ||
                settings.backend == HostJITSettings.Backend.jitStreamerLegacy.rawValue {
                HStack {
                    Text("Address")
                    Spacer()
                    TextField("Address", text: Binding(
                        get: { settings.address },
                        set: { update(actions.setJITAddress($0)) }
                    ), prompt: Text(addressPlaceholder))
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("host-jit-address")
                }
            }
            if settings.backend == HostJITSettings.Backend.sideJITServer.rawValue {
                HStack {
                    Text("UDID")
                    Spacer()
                    TextField("UDID", text: Binding(
                        get: { settings.deviceUDID },
                        set: { update(actions.setJITDeviceUDID($0)) }
                    ), prompt: Text(""))
                    .multilineTextAlignment(.trailing)
                    .accessibilityIdentifier("host-jit-udid")
                }
            }
            Picker("JIT Enabler", selection: Binding(
                get: { settings.backend },
                set: { value in
                    if let backend = HostJITSettings.Backend(rawValue: value) {
                        update(actions.setJITBackend(backend))
                    }
                }
            )) {
                if HostJITSettings.Backend(rawValue: settings.backend) == nil {
                    Text("Unknown (\(settings.backend))").tag(settings.backend)
                }
                ForEach(HostJITSettings.Backend.allCases, id: \.rawValue) { backend in
                    Text(displayName(backend)).tag(backend.rawValue)
                }
            }
            .accessibilityIdentifier("host-jit-enabler")
        } header: {
            Text("JIT")
        } footer: {
            Text("Set up your JIT enabler. Local Network permission may be required.")
        }
    }

    private var addressPlaceholder: String {
        settings.backend == HostJITSettings.Backend.sideJITServer.rawValue
            ? "http://x.x.x.x:8080" : "http://[fd00::]:9172"
    }

    private func update(_ updated: HostJITSettings?) {
        if let updated {
            settings = updated
        } else {
            failed = true
        }
    }

    private func displayName(_ backend: HostJITSettings.Backend) -> String {
        switch backend {
        case .sideJITServer: "SideJITServer/JITStreamer 2.0"
        case .stikDebug: "StikDebug"
        case .jitStreamerLegacy: "JitStreamer-EB (Relaunch)"
        case .stikDebugMultitask: "StikDebug (Another LiveContainer/Multitask)"
        case .sideStore: "SideStore"
        case .stosDebug: "StosDebug"
        case .stosDebugMultitask: "StosDebug (Another LiveContainer/Multitask)"
        }
    }
}
