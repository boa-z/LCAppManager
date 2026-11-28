import LCManagerKit
import SwiftUI

struct MultipleLiveContainersView: View {
    @State var settings: HostMultipleInstances
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedInstance: HostMultipleInstances.Instance?
    @State private var confirmsInstallation = false
    @State private var exporting = false
    @State private var sharedArchive: URL?
    @State private var showsShare = false
    @State private var showsError = false
    @State private var error: Text = Text("")
    private let host = HostActionClient()

    var body: some View {
        Form {
            Section("Install Another LiveContainer") {
                installButton(.second)
                installButton(.third)
            }
            Section {
                ForEach(settings.priority) { instance in
                    Text(instance.name)
                }
                .onMove(perform: move)
            } header: {
                Text("Launch Priority")
            } footer: {
                Text("Drag LiveContainers to choose which one is tried first when launching shared apps.")
            }
            Section("Miscellaneous") {
                Toggle("Set Category as Game", isOn: option(.gameCategory, \.gameCategory))
                Toggle("Allow Game Mode", isOn: option(.gameMode, \.gameMode))
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Multiple LiveContainers")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(exporting)
        .overlay {
            if exporting {
                ProgressView("Creating IPA…")
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { phase in
            if phase == .active { reload() }
        }
        .alert("Install Another LiveContainer", isPresented: $confirmsInstallation, presenting: selectedInstance) { instance in
            if settings.builtInSideStore {
                Button("Install with Built-in SideStore") { export(instance, builtIn: true) }
            }
            Button("Continue") { export(instance, builtIn: false) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("LiveContainer will generate the ipa for another LiveContainer. Please share it to \(settings.store) to install it, Continue?")
        }
        .alert("Error", isPresented: $showsError) {
            Button("OK", role: .cancel) {}
        } message: {
            error
        }
        .sheet(isPresented: $showsShare, onDismiss: { sharedArchive = nil }) {
            if let sharedArchive {
                ShareURLSheet(url: sharedArchive)
            }
        }
    }

    private func installButton(_ instance: HostMultipleInstances.Instance) -> some View {
        let installed = settings.priority.contains(instance)
        return Button {
            guard settings.canInstall else {
                showError(Text("Unsupported installation method. Please use AltStore or SideStore to setup this feature."))
                return
            }
            selectedInstance = instance
            confirmsInstallation = true
        } label: {
            HStack {
                Text(instance.name)
                Spacer()
                Text(installed ? "✓" : "✗")
                    .foregroundStyle(installed ? .green : .gray)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityValue(installed ? Text("Installed") : Text("Not Installed"))
        .accessibilityIdentifier("install-\(instance.rawValue)")
    }

    private func move(from indices: IndexSet, to destination: Int) {
        var order = settings.priority
        order.move(fromOffsets: indices, toOffset: destination)
        save(host.setInstancePriority(order, expected: settings.priority))
    }

    private func option(_ option: HostMultipleInstances.InstallationOption,
                        _ value: KeyPath<HostMultipleInstances, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: value] }, set: { save(host.setInstanceOption(option, enabled: $0)) })
    }

    private func save(_ updated: HostMultipleInstances?) {
        if let updated {
            settings = updated
        } else {
            reload()
            showError(Text("Couldn’t Update Setting"))
        }
    }

    private func reload() {
        if let current = host.multipleInstances() { settings = current }
    }

    private func export(_ instance: HostMultipleInstances.Instance, builtIn: Bool) {
        exporting = true
        Task {
            let result = await host.archiveInstance(instance, builtInSideStore: builtIn)
            exporting = false
            switch result {
            case .share(let archive):
                sharedArchive = archive
                showsShare = true
            case .opened: break
            case .unavailable:
                showError(Text("Unsupported installation method. Please use AltStore or SideStore to setup this feature."))
            case .busy: showError(Text("LiveContainer is busy. Try again when the current operation finishes."))
            case .failed(let message):
                showError(message.map { Text(verbatim: $0) } ?? Text("Couldn’t Create LiveContainer IPA"))
            }
        }
    }

    private func showError(_ message: Text) {
        error = message
        showsError = true
    }
}
