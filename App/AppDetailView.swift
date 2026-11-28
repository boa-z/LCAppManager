import LCManagerKit
import SwiftUI
import UniformTypeIdentifiers

struct AppDetailView: View {
    let app: LCManagedApp
    let isDemo: Bool
    let reload: () async -> Void
    let updatingProtection: Bool
    let canProtect: Bool
    let updateProtection: (HostProtectionAction, LCManagedApp) -> Void
    let defaultContainerDidChange: (LCManagedApp, LCAppContainer) -> Void
    let moveDidFinish: (LCAppID.Scope) async -> Void
    @State private var remark = ""
    @State private var savedRemark = ""
    @State private var isSaving = false
    @State private var saveFailed = false
    @State private var showsNewContainer = false
    @State private var showsUnusedContainers = false
    @State private var showsExternalFolderPicker = false
    @State private var showsExternalFolderWarning = false
    @State private var pendingExternalFolder: URL?
    @State private var tweakFolder: HostAppTweakFolder?
    @State private var newContainerName = ""
    @State private var newContainerID = UUID()
    @State private var showsStorageConfirmation = false
    @State private var storageError: String?
    @State private var signingAvailability: HostActionClient.AppSigningState?
    private let host = HostActionClient()

    private var canEditData: Bool {
        !isDemo && !app.isLocked && !app.isHidden && host.canEditSettings(for: app.id.scope)
    }

    private var canEditRuntime: Bool {
        app.isLocked || app.isHidden
            ? host.canEditProtectedLaunchPreferences && host.canEditSettings(for: app.id.scope)
            : canEditData
    }

    private var canManageContainers: Bool {
        !isDemo && host.canManageContainers(for: app.id.scope, protected: app.isLocked || app.isHidden)
    }

    private var isProtected: Bool { app.isLocked || app.isHidden }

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
                AppSigningSection(app: app, isSaving: $isSaving, availability: $signingAvailability, reload: reload)
                statisticsSection
            }
        }
        .modifier(NewDataFolderPresentation(isPresented: $showsNewContainer, name: $newContainerName,
                                            create: createContainer))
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
        .task(id: app) {
            if !isDemo {
                tweakFolder = host.appTweakFolder(for: app)
                while !Task.isCancelled {
                    signingAvailability = host.appSigningState(for: app)
                    guard signingAvailability?.busy == true else { break }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        .sheet(isPresented: $showsUnusedContainers) {
            UnusedContainersView(app: app, reload: reload)
        }
        .fileImporter(isPresented: $showsExternalFolderPicker, allowedContentTypes: [.folder],
                      onCompletion: selectExternalFolder)
        .alert("Adding Non-Local Container", isPresented: $showsExternalFolderWarning) {
            Button("Continue") {
                if let folder = pendingExternalFolder { bindExternalFolder(folder) }
                pendingExternalFolder = nil
            }
            Button("Cancel", role: .cancel) { pendingExternalFolder = nil }
        } message: {
            Text("Adding a container in a non-local storage is not supported by most apps and will result in undefined behavior including crash. Continue?")
        }
        .alert("Error", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer declined the change. Check the current settings and try again.")
        }
        .alert(storageTitle, isPresented: $showsStorageConfirmation) {
            Button("Move", action: moveStorage)
            Button("Cancel", role: .cancel) {}
        } message: {
            if app.id.scope == .private {
                Text("Moving this app to App Group allows other LiveContainers to run this app with all its data and tweak preserved. If you want to access its data and tweak again from the file app, move it back.")
            } else {
                Text("Moving this app to Private Document Folder allows you to access its data and tweaks in the Files app, but it can not be run by other LiveContainers.")
            }
        }
        .alert("Error", isPresented: Binding(
            get: { storageError != nil },
            set: { if !$0 { storageError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storageError ?? "")
        }
    }

    private var dataSection: some View {
        Section("Data") {
            HStack {
                Text("Bundle Folder")
                Spacer()
                Text(app.id.relativeBundleDirectory)
                    .foregroundStyle(.gray)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            HStack {
                Text("Remark")
                Spacer()
                if canEditData || ((app.isLocked || app.isHidden) && host.canEditProtectedRemark(for: app.id.scope)) {
                    TextField("Enter remark...", text: $remark)
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.gray)
                        .accessibilityIdentifier("app-remark")
                        .onChange(of: remark) { value in setRemark(value) }
                } else {
                    Text(app.remark ?? "").foregroundStyle(.gray)
                }
            }
            AppTweakFolderRow(app: app, canEdit: canEditRuntime && app.id.scope == .private, setting: $tweakFolder)
            if app.bundleIdentifier != Bundle.main.bundleIdentifier &&
                host.canMoveAppStorage(from: app.id.scope) {
                Button(storageTitle) { showsStorageConfirmation = true }
                    .disabled(isProtected ? !host.canMoveAppStorage(from: app.id.scope, protected: true) : !canEditData)
            }
        }
    }

    private var storageTitle: LocalizedStringKey {
        app.id.scope == .private ? "Convert to Shared App" : "Convert to Private App"
    }

    private func moveStorage() {
        isSaving = true
        Task {
            let result: HostActionClient.AppStorageMove
            if isProtected {
                result = host.moveAppStorage(for: app)
            } else {
                result = await Task.detached(priority: .userInitiated) { [app] in
                    HostActionClient().moveAppStorage(for: app)
                }.value
            }
            switch result {
            case .moved:
                await moveDidFinish(app.id.scope == .private ? .shared : .private)
            case .inUse:
                storageError = "A data folder is in use. Return to My Apps in the LiveContainer running this app and try again."
            case .conflict:
                storageError = "A destination folder already exists or another app uses one of these folders."
            case .incomplete:
                storageError = "The move failed and some folders could not be restored to their original location."
            case .failed:
                storageError = "LiveContainer declined the move. Check the current app and its folders and try again."
            }
            isSaving = false
        }
    }

    private var containersSection: some View {
        Section("Containers") {
            ForEach(app.containers) { container in
                if canManageContainers {
                    NavigationLink {
                        ContainerDetailView(app: app, container: container, reload: reload) {
                            defaultContainerDidChange(app, container)
                        }
                    } label: {
                        Text(container.name)
                    }
                } else {
                    Text(container.name)
                }
            }
            if canManageContainers && app.containers.count < 128 {
                Button("New Data Folder") {
                    newContainerID = UUID()
                    newContainerName = newContainerID.uuidString
                    showsNewContainer = true
                }
                if host.canBindExternalContainer(for: app) {
                    Button("Select External Data Folder") { showsExternalFolderPicker = true }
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
                        .transition(.opacity.combined(with: .slide))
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
                Text(date, formatter: Self.statisticsDateFormatter)
                    .foregroundStyle(.gray)
            } else {
                Text("Unknown").foregroundStyle(.gray)
            }
        }
    }

    private static let statisticsDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        return formatter
    }()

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
        let identity = newContainerID
        save { [app] in HostActionClient().createContainer(named: name, identity: identity, for: app) }
    }

    private func selectExternalFolder(_ result: Result<URL, Error>) {
        do {
            let folder = try result.get()
            guard folder.startAccessingSecurityScopedResource() else {
                saveFailed = true
                return
            }
            defer { folder.stopAccessingSecurityScopedResource() }
            let values = try folder.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsInternalKey])
            if values.volumeIsLocal == true && values.volumeIsInternal == true {
                bindExternalFolder(folder)
            } else {
                pendingExternalFolder = folder
                showsExternalFolderWarning = true
            }
        } catch {
            saveFailed = true
        }
    }

    private func bindExternalFolder(_ folder: URL) {
        save { [app] in HostActionClient().bindExternalContainer(at: folder, to: app) }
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
                NewContainerView(name: $name, create: create)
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
                    Menu {
                        Picker("", selection: Binding(
                            get: { setting.selected },
                            set: { select($0, expected: setting.selected) }
                        )) {
                            Label("None", systemImage: "nosign").tag("")
                            ForEach(folders, id: \.self) { folder in
                                Text(folder).tag(folder)
                            }
                            if !setting.selected.isEmpty && !folders.contains(setting.selected) {
                                Text(setting.selected).tag(setting.selected).disabled(true)
                            }
                        }
                    } label: {
                        HStack {
                            Text("Tweak Folder").foregroundStyle(.primary)
                            Spacer()
                            selectionLabel(setting)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .accessibilityIdentifier("app-tweak-folder")
                } else {
                    HStack {
                        Text("Tweak Folder")
                        Spacer()
                        selectionLabel(setting)
                            .foregroundStyle(.gray)
                            .multilineTextAlignment(.trailing)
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

    private func selectionLabel(_ setting: HostAppTweakFolder) -> Text {
        setting.selected.isEmpty ? Text("None") : Text(verbatim: setting.selected)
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
