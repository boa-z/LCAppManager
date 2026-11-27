import LCManagerKit
import SwiftUI

struct AppDetailView: View {
    let app: LCManagedApp
    let isDemo: Bool
    let reload: () async -> Void
    @State private var remark = ""
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var showsNewContainer = false
    @State private var showsUnusedContainers = false
    @State private var tweakFolder: HostAppTweakFolder?

    private var canEdit: Bool {
        !isDemo && HostActionClient().canEditSettings(for: app.id.scope)
    }

    private var canManageContainers: Bool {
        !isDemo && HostActionClient().canManageContainers(for: app.id.scope)
    }

    var body: some View {
        Form {
            Section(isDemo ? "Sample app details" : "App details") {
                DetailField(label: "Bundle identifier", value: app.bundleIdentifier)
                DetailField(label: "Version", value: app.version)
                DetailField(label: "Storage", value: app.id.scope.rawValue)
                DetailField(label: "Bundle directory", value: app.id.relativeBundleDirectory)
                if let lastLaunched = app.lastLaunched {
                    DetailField(label: "Last Opened", value: lastLaunched.formatted())
                }
                if let installationDate = app.installationDate {
                    DetailField(label: "Installation Date", value: installationDate.formatted())
                }
                if canEdit {
                    TextField("Remark", text: $remark)
                        .accessibilityIdentifier("app-remark")
                    if remark != (app.remark ?? "") {
                        Button("Save Remark") {
                            let value = remark
                            save { [app] in HostActionClient().setRemark(value, for: app) }
                        }
                        .disabled(remark.utf16.count > 1024)
                    }
                } else if let remark = app.remark {
                    DetailField(label: "Remark", value: remark)
                }
                if tweakFolder != nil {
                    AppTweakFolderRow(app: app, canEdit: canEdit, setting: $tweakFolder)
                }
            }
            if app.is32Bit || app.needsJIT {
                Section("Runtime") {
                    if app.is32Bit {
                        DetailField(label: "Architecture", value: "32-bit")
                    }
                    DetailField(label: "Requires JIT", value: app.needsJIT ? "Yes" : "No")
                }
            }
            if !isDemo && HostActionClient().canReadLaunchPreferences {
                Section {
                    NavigationLink {
                        AppLaunchSettingsView(app: app, canEdit: canEdit)
                    } label: {
                        Text("Launch Settings")
                    }
                }
            }
            if !app.containers.isEmpty || canManageContainers {
                Section("Containers") {
                    ForEach(app.containers) { container in
                        if canManageContainers {
                            NavigationLink {
                                ContainerDetailView(app: app, container: container, reload: reload)
                            } label: {
                                if container.id == app.defaultContainerID {
                                    Label(container.name, systemImage: "checkmark.circle")
                                        .accessibilityValue("Default")
                                } else {
                                    Text(container.name)
                                }
                            }
                        } else if container.id == app.defaultContainerID {
                            Label(container.name, systemImage: "checkmark.circle")
                                .accessibilityValue("Default")
                        } else if canEdit {
                            Menu {
                                Button("Set as Default") {
                                    save { [app] in HostActionClient().setDefaultContainer(container, for: app) }
                                }
                            } label: {
                                Label(container.name, systemImage: "folder")
                            }
                        } else {
                            Text(container.name)
                        }
                    }
                    if canManageContainers && app.containers.count < 128 {
                        Button("Create Data Container") {
                            showsNewContainer = true
                        }
                        if app.id.scope == .private && HostActionClient().canRebindPrivateContainers {
                            Button("Select Unused Containers") {
                                showsUnusedContainers = true
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isSaving)
        .onAppear { remark = app.remark ?? "" }
        .onChange(of: app.remark) { updated in remark = updated ?? "" }
        .task {
            if !isDemo {
                tweakFolder = HostActionClient().appTweakFolder(for: app)
            }
        }
        .sheet(isPresented: $showsNewContainer) {
            NewContainerView(app: app, reload: reload)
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
                    DetailField(label: "Tweak Folder", value: setting.selected.isEmpty ? "None" : setting.selected)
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
