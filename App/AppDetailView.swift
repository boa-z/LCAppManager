import LCManagerKit
import SwiftUI

struct AppDetailView: View {
    let app: LCManagedApp
    let isDemo: Bool
    let reload: () async -> Void
    let updatingProtection: Bool
    let canProtect: Bool
    let updateProtection: (HostProtectionAction, LCManagedApp) -> Void
    @State private var remark = ""
    @State private var savedRemark = ""
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var showsNewContainer = false
    @State private var showsUnusedContainers = false
    @State private var tweakFolder: HostAppTweakFolder?
    @State private var newContainerName = ""
    private let host = HostActionClient()

    private var canEditData: Bool {
        !isDemo && !app.isLocked && !app.isHidden && host.canEditSettings(for: app.id.scope)
    }

    private var canEditRuntime: Bool {
        app.isLocked || app.isHidden ? host.canEditProtectedLaunchPreferences : canEditData
    }

    private var canManageContainers: Bool {
        !isDemo && !app.isLocked && !app.isHidden && host.canManageContainers(for: app.id.scope)
    }

    var body: some View {
        Form {
            if isDemo {
                Section("Sample app details") {
                    DetailField(label: "Bundle identifier", value: app.bundleIdentifier)
                    DetailField(label: "Version", value: app.version)
                    DetailField(label: "Storage", value: app.id.scope.rawValue)
                    DetailField(label: "Bundle directory", value: app.id.relativeBundleDirectory)
                }
            } else {
                dataSection
                containersSection
                AppRuntimeSettingsRows(app: app, canEdit: canEditRuntime, failed: $saveFailed) {
                    protectionSection
                }
                statisticsSection
            }
        }
        .modifier(NewDataFolderPresentation(isPresented: $showsNewContainer, name: $newContainerName,
                                            create: createContainer, app: app, reload: reload))
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isSaving || updatingProtection)
        .onAppear {
            savedRemark = app.remark ?? ""
            remark = savedRemark
        }
        .onDisappear {
            if !isDemo {
                Task { await reload() }
            }
        }
        .onChange(of: app.remark) { updated in
            savedRemark = updated ?? ""
            remark = savedRemark
        }
        .task(id: app.isLocked) {
            if !isDemo {
                tweakFolder = host.appTweakFolder(for: app)
            }
        }
        .sheet(isPresented: $showsUnusedContainers) {
            UnusedContainersView(app: app, reload: reload)
        }
        .alert("Couldn’t Save App Settings", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer declined the change. Check the current settings and try again.")
        }
    }

    private var dataSection: some View {
        Section("Data") {
            HStack {
                Text("Bundle Folder")
                Spacer()
                Text(app.id.relativeBundleDirectory)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            HStack {
                Text("Remark")
                Spacer()
                if canEditData {
                    TextField("Enter remark...", text: $remark)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("app-remark")
                        .onChange(of: remark) { value in setRemark(value) }
                } else {
                    Text(app.remark ?? "").foregroundStyle(.secondary)
                }
            }
            AppTweakFolderRow(app: app, canEdit: canEditRuntime && app.id.scope == .private, setting: $tweakFolder)
        }
    }

    private var containersSection: some View {
        Section("Containers") {
            ForEach(app.containers) { container in
                if canManageContainers {
                    NavigationLink {
                        ContainerDetailView(app: app, container: container, reload: reload)
                    } label: {
                        Text(container.name)
                    }
                } else {
                    Text(container.name)
                }
            }
            if canManageContainers && app.containers.count < 128 {
                Button("New Data Folder") {
                    newContainerName = ""
                    showsNewContainer = true
                }
                if app.id.scope == .private && host.canRebindPrivateContainers {
                    Button("Select Unused Containers") { showsUnusedContainers = true }
                }
            }
        }
    }

    @ViewBuilder
    private var protectionSection: some View {
        if canProtect {
            Section {
                Toggle("Lock App", isOn: Binding(get: { app.isLocked }, set: { locked in
                    updateProtection(locked ? .lock : .unlock, app)
                }))
                .accessibilityIdentifier("app-lock")
                if app.isLocked {
                    Toggle("Hide App", isOn: Binding(get: { app.isHidden }, set: { hidden in
                        updateProtection(hidden ? .hide : .unhide, app)
                    }))
                    .accessibilityIdentifier("app-hide")
                    .transition(.opacity.combined(with: .slide))
                }
            } footer: {
                if app.isLocked {
                    Text("To completely hide apps, enable Strict Hiding mode in settings.")
                }
            }
            .animation(.default, value: app.isLocked)
        }
    }

    private var statisticsSection: some View {
        Section("Statistics") {
            statistic("Last Opened", date: app.lastLaunched)
            statistic("Installation Date", date: app.installationDate)
        }
    }

    private func statistic(_ title: LocalizedStringKey, date: Date?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let date {
                Text(date.formatted(date: .numeric, time: .standard))
                    .foregroundStyle(.secondary)
            } else {
                Text("Unknown").foregroundStyle(.secondary)
            }
        }
    }

    private func setRemark(_ value: String) {
        guard value != savedRemark else { return }
        guard value.utf16.count <= 1024 else {
            remark = savedRemark
            return
        }
        if host.setRemark(value, expected: savedRemark, for: app) {
            savedRemark = value
        } else {
            remark = savedRemark
            saveFailed = true
            Task { await reload() }
        }
    }

    private func createContainer() {
        let name = newContainerName
        save { [app] in HostActionClient().createContainer(named: name, for: app) }
    }

    private func save(_ update: @escaping @Sendable () -> Bool) {
        isSaving = true
        Task {
            let saved = await Task.detached(priority: .userInitiated, operation: update).value
            await reload()
            isSaving = false
            saveFailed = !saved
        }
    }
}

private struct NewDataFolderPresentation: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var name: String
    let create: () -> Void
    let app: LCManagedApp
    let reload: () async -> Void

    func body(content: Content) -> some View {
        if #available(iOS 16, *) {
            content.alert("Enter the name of new folder", isPresented: $isPresented) {
                TextField("", text: $name).accessibilityIdentifier("container-name")
                Button("OK", action: create)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.utf16.count > 1024)
                Button("Cancel", role: .cancel) {}
            }
        } else {
            content.sheet(isPresented: $isPresented) {
                NewContainerView(app: app, reload: reload)
            }
        }
    }
}

struct AppTweakFolderRow: View {
    let app: LCManagedApp
    let canEdit: Bool
    @Binding var setting: HostAppTweakFolder?
    @State private var saveFailed = false

    var body: some View {
        if let setting {
            Group {
                if canEdit, let folders = setting.folders {
                    Picker("Tweak Folder", selection: Binding(
                        get: { setting.selected },
                        set: { select($0, expected: setting.selected) }
                    )) {
                        Label("None", systemImage: "nosign").tag("")
                        ForEach(folders, id: \.self) { folder in
                            Text(folder).tag(folder)
                        }
                        if !setting.selected.isEmpty && !folders.contains(setting.selected) {
                            Text(setting.selected).tag(setting.selected)
                                .disabled(true)
                        }
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("app-tweak-folder")
                } else {
                    HStack {
                        Text("Tweak Folder")
                        Spacer()
                        Text(setting.selected.isEmpty ? "None" : setting.selected)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .alert("Couldn’t Change Tweak Folder", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The folder or its assignment changed. Check the available folders and try again.")
            }
        }
    }

    private func select(_ folder: String, expected: String) {
        guard folder != expected else { return }
        let host = HostActionClient()
        if let updated = host.appTweakFolder(for: app, selection: folder, expected: expected) {
            setting = updated
        } else {
            setting = host.appTweakFolder(for: app)
            saveFailed = true
        }
    }
}
