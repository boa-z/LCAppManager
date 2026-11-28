import LCManagerKit
import SwiftUI

struct EmulatorPickerSection: View {
    var app: LCManagedApp? = nil
    var canEdit = true
    @Binding var setting: HostEmulatorPreference?
    var includesSection = true
    @State private var failed = false

    private var title: LocalizedStringKey {
        app == nil ? "Default 32-bit emulator" : "32-bit emulator"
    }

    var body: some View {
        Group {
            if let setting {
                if includesSection {
                    Section { picker(setting) }
                } else {
                    picker(setting)
                }
            }
        }
        .alert("Couldn’t Change Emulator", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The selection or installed apps changed. Check the available emulators and try again.")
        }
    }

    private func picker(_ setting: HostEmulatorPreference) -> some View {
        Picker(title, selection: Binding(
            get: { setting.selected },
            set: { select($0, expected: setting.selected) }
        )) {
            Text(app == nil ? "None" : "Default").tag("")
            ForEach(setting.choices.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
                Text($0.name).tag($0.id)
            }
            if !setting.selected.isEmpty && !setting.choices.contains(where: { $0.id == setting.selected }) {
                Text("Unavailable").tag(setting.selected).disabled(true)
            }
        }
        .disabled(!canEdit)
        .accessibilityIdentifier(app == nil ? "host-emulator" : "app-emulator")
    }

    private func select(_ selection: String, expected: String) {
        guard selection != expected else { return }
        let host = HostActionClient()
        if let updated = host.emulatorPreference(for: app, selection: selection, expected: expected) {
            setting = updated
        } else {
            setting = host.emulatorPreference(for: app)
            failed = true
        }
    }
}
