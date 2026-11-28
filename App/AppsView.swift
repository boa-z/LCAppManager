import LCManagerKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct AppsView: View {
    let repository: AppRepository
    @Binding var sourceInstallURL: URL?
    @Binding var redirectedURL: URL?
    let strictHiding: Bool?
    let isSelected: Bool
    let switchMode: () -> Void
    @State private var snapshot: AppRepository.Snapshot?
    @State private var query = ""
    @State private var isRefreshing = false
    @State private var showsHost = false
    @State private var showsInstall = false
    @State private var showsFilePicker = false
    @State private var isFilePickerOnScreen = false
    @State private var pickedArchive: URL?
    @State private var downloadedArchive: URL?
    @State private var isStagingInstall = false
    @State private var installFraction: Double?
    @State private var installArchiveName = ""
    @State private var installError: String?
    @State private var signingWarning: String?
    @State private var localInstallReady = false
    @State private var showsInstallChoices = false
    @State private var installChoices: [HostActionClient.LocalInstallChoice] = []
    @State private var needsHostReview = false
    @State private var localInstallFailed = false
    @State private var localInstallHandoffFailed = false
    @State private var showsCustomSort = false
    @State private var failedSwitch = false
    @State private var launchInProgress = false
    @State private var launchError: String?
    @State private var protectedApps: [LCManagedApp]?
    @State private var lockedPreviews: [LCManagedApp]?
    @State private var protectionSessionID: UUID?
    @State private var protectionTarget: LCAppID?
    @State private var closingProtection = false
    @State private var protectedSettingsApp: LCManagedApp?
    @State private var hiddenPlaceholderCount: Int?
    @State private var hiddenPresentationRequest = UUID()
    @State private var updatingProtection = false
    @State private var protectionFailed = false
    @Environment(\.openNativeGuestWindow) private var openNativeGuestWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var failedCopyLaunchURL = false
    @State private var homeScreenRequest: HomeScreenRequest?
    @State private var showsIconStyle = false
    @State private var iconDocument: AppIconDocument?
    @State private var iconFilename = ""
    @State private var showsIconExporter = false
    @State private var webClipURL: URL?
    @State private var showsWebClipInstaller = false
    @State private var failedHomeScreenItem = false
    @State private var failedOpenDataFolder = false
    @State private var uninstallResult: String?
    @State private var isUninstalling = false
    @State private var chosenContainers: [LCAppID: String] = [:]
    @AppStorage("apps-sort-mode") private var savedSortMode: String?
    @AppStorage("apps-sort-custom") private var savedCustomOrder = Data()

    private struct HomeScreenRequest {
        let item: HostActionClient.HomeScreenItem
        let app: LCManagedApp
        let container: LCAppContainer?
    }

    private var sortMode: AppSortOrder {
        if let savedSortMode, let mode = AppSortOrder(rawValue: savedSortMode) {
            return mode
        }
        if let ascending = UserDefaults.standard.object(forKey: "apps-sort-ascending") as? Bool {
            return ascending ? .alphabetical : .reverseAlphabetical
        }
        return .defaultOrder
    }

    private var customOrder: [String] {
        (try? JSONDecoder().decode([String].self, from: savedCustomOrder)) ?? []
    }

    var body: some View {
        Group {
            if #available(iOS 16, *) {
                NavigationStack {
                    screen.navigationDestination(for: LCManagedApp.self) { app in
                        details(for: app, isDemo: snapshot?.host.connection == .demo)
                    }
                }
            } else {
                NavigationView { screen }
                    .navigationViewStyle(.stack)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { closeProtection() }
            if phase == .active, snapshot?.host.connection == .connected {
                HostActionClient().markLauncherReady()
            }
        }
        .onChange(of: isSelected) { selected in
            if selected { openRedirectedURL() } else { closeProtection() }
        }
        .onChange(of: redirectedURL) { _ in openRedirectedURL() }
        .onAppear { openRedirectedURL() }
        .onDisappear {
            closeProtection()
        }
    }

    private var appList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let installFraction {
                    ProgressView("Installing \(installArchiveName)…", value: installFraction)
                }
                if let snapshot {
                    Text(message(for: snapshot.host.connection))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("connection-message")
                    if let error = snapshot.error {
                        Text(error == .disconnected ? "No compatible host is connected." : "The host cannot supply a filtered app list.")
                            .multilineTextAlignment(.center)
                    } else {
                        appsSection(snapshot)
                    }
                } else {
                    ProgressView("Checking host…")
                }
            }
            .padding()
        }
        .navigationTitle("My Apps")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Name or bundle identifier")
        .refreshable { await refresh() }
        .task { await refresh() }
        .onChange(of: strictHiding) { _ in
            Task { await refreshHiddenAppPresentation() }
        }
        .task(id: sourceInstallURL) {
            if sourceInstallURL != nil {
                if isStagingInstall || installFraction != nil || localInstallReady || showsInstallChoices || needsHostReview {
                    sourceInstallURL = nil
                } else {
                    showsInstall = true
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if snapshot?.host.connection == .connected && HostActionClient().isAvailable {
                    Menu {
                        if HostActionClient().canInstallLocalArchive {
                            Button {
                                isFilePickerOnScreen = true
                                showsFilePicker = true
                            } label: {
                                Label("Install IPA File", systemImage: "doc.badge.plus")
                            }
                        }
                        Button { showsInstall = true } label: {
                            Label("Install from URL", systemImage: "link.badge.plus")
                        }
                    } label: {
                        if isStagingInstall || installFraction != nil {
                            ProgressView()
                        } else {
                            Label("Add", systemImage: "plus")
                        }
                    }
                    .disabled(isStagingInstall || installFraction != nil)
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(isRefreshing)
                .accessibilityIdentifier("refresh")
                Button {
                    showsHost = true
                } label: {
                    Label("Host diagnostics", systemImage: "info.circle")
                }
                .disabled(snapshot == nil)
                .accessibilityIdentifier("host-diagnostics")
                Menu {
                    Picker("Sort by", selection: Binding(get: { sortMode }, set: { mode in
                        savedSortMode = mode.rawValue
                        if mode == .custom { showsCustomSort = true }
                    })) {
                        ForEach(AppSortOrder.allCases, id: \.self) { mode in
                            Label(mode.title, systemImage: mode.systemImage).tag(mode)
                        }
                    }
                    if sortMode == .custom {
                        Button { showsCustomSort = true } label: {
                            Label("Rearrange", systemImage: "slider.horizontal.3")
                        }
                    }
                } label: {
                    Label("Sort by", systemImage: "line.3.horizontal.decrease.circle")
                }
            }
        }
    }

    private var appListWithHomeScreenActions: some View {
        appList
            .alert("Couldn’t Copy Launch URL", isPresented: $failedCopyLaunchURL) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Refresh the app list and check that the selected copy and container are still available.")
            }
            .alert("Icon Style", isPresented: $showsIconStyle, presenting: homeScreenRequest) { request in
                ForEach(HostActionClient.ShortcutIconStyle.allCases, id: \.self) { style in
                    Button(style.rawValue.capitalized) { exportHomeScreenItem(request, style: style) }
                }
                Button("Cancel", role: .cancel) { homeScreenRequest = nil }
            }
            .alert("Couldn’t Prepare Home Screen Item", isPresented: $failedHomeScreenItem) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check that the selected app and container are still available.")
            }
            .fileExporter(isPresented: $showsIconExporter, document: iconDocument, contentType: .png,
                          defaultFilename: iconFilename) { result in
                if case .failure = result { failedHomeScreenItem = true }
            }
            .sheet(isPresented: $showsWebClipInstaller, onDismiss: { webClipURL = nil }) {
                if let webClipURL { WebClipInstaller(url: webClipURL).ignoresSafeArea() }
            }
    }

    private var screen: some View {
        appListWithHomeScreenActions
        .alert("Couldn’t Open App", isPresented: $failedSwitch) {
            Button("OK", role: .cancel) {}
        } message: {
            if let launchError {
                Text(verbatim: launchError)
            } else {
                Text("LiveContainer could not open this copy. Refresh the list or check for another app with the same install folder.")
            }
        }
        .alert("Couldn’t Open Data Folder", isPresented: $failedOpenDataFolder) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the selected container still exists and Files is available.")
        }
        .alert("Uninstall", isPresented: Binding(get: { uninstallResult != nil }, set: {
            if !$0 { uninstallResult = nil }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(uninstallResult ?? "")
        }
        .sheet(isPresented: $showsHost) {
            if let host = snapshot?.host {
                HostStatusView(host: host, switchMode: switchMode)
            }
        }
        .sheet(isPresented: $showsInstall, onDismiss: downloadSheetDidDismiss) {
            InstallURLView(initialURL: sourceInstallURL) { file in
                downloadedArchive = file
            }
        }
        .sheet(isPresented: $showsFilePicker, onDismiss: filePickerDidDismiss) {
            CopiedDocumentPicker(types: ["ipa", "tipa"].compactMap { UTType(filenameExtension: $0) }) { url in
                pickedArchive = url
                showsFilePicker = false
                if !isFilePickerOnScreen { stagePickedArchive() }
            }
        }
        .alert("Install IPA?", isPresented: $localInstallReady) {
            Button("Install") { installArchive() }
            Button("Cancel", role: .cancel) { HostActionClient().discardStagedArchive() }
        } message: {
            Text(installArchiveName)
        }
        .alert("Installation", isPresented: $showsInstallChoices) {
            ForEach(installChoices) { choice in
                Button(role: choice.replaces ? .destructive : nil) { installArchive(choice: choice.id) } label: {
                    if choice.replaces {
                        Text(choice.scope == "shared" ? "\(choice.directory) · Shared" : choice.directory)
                    } else {
                        Text("Install as New App")
                    }
                }
            }
            Button("Abort Installation", role: .cancel) { HostActionClient().discardStagedArchive() }
        } message: {
            if installChoices.contains(where: \.replaces) {
                Text("Choose an existing copy to replace, or install a new copy.")
            } else {
                Text("You can install the archive as a separate copy.")
            }
        }
        .alert("Review in LiveContainer", isPresented: $needsHostReview) {
            Button("Open LiveContainer") {
                localInstallHandoffFailed = !HostActionClient().openHostForLocalInstall()
            }
            if HostActionClient().canInstallInPlace {
                Button("Cancel", role: .cancel) { HostActionClient().discardStagedArchive() }
            } else {
                Button("Later", role: .cancel) {}
            }
        } message: {
            Text("Review this installation in LiveContainer within 10 minutes.")
        }
        .alert("Couldn’t Open LiveContainer", isPresented: $localInstallHandoffFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Host did not accept the transition. Reopen LiveContainer to review the request.")
        }
        .alert("Couldn’t Install IPA", isPresented: $localInstallFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(installError ?? "Check that the archive is accessible and that LiveContainer has no pending request.")
        }
        .alert("Signing Warning", isPresented: Binding(get: { signingWarning != nil }, set: {
            if !$0 { signingWarning = nil }
        })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(signingWarning ?? "")
        }
        .sheet(isPresented: $showsCustomSort) {
            CustomAppSortView(apps: sortMode.sort(snapshot.map(appList) ?? [], customOrder: customOrder)) { apps in
                if let data = try? JSONEncoder().encode(apps.map(AppSortOrder.customIdentifier(for:))) {
                    savedCustomOrder = data
                }
            }
        }
        .sheet(item: $protectedSettingsApp) { app in
            NavigationView {
                AppLaunchSettingsView(app: app, canEdit: true)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { protectedSettingsApp = nil }
                        }
                    }
            }
            .navigationViewStyle(.stack)
            .privacySensitive()
        }
        .alert("Couldn’t Update Protection", isPresented: $protectionFailed) {
            Button("OK", role: .cancel) {}
        }
    }

    @MainActor
    private func filePickerDidDismiss() {
        isFilePickerOnScreen = false
        stagePickedArchive()
    }

    @MainActor
    private func stagePickedArchive() {
        guard let url = pickedArchive else { return }
        pickedArchive = nil
        stageArchive(url, downloaded: false)
    }

    @MainActor
    private func downloadSheetDidDismiss() {
        sourceInstallURL = nil
        guard let file = downloadedArchive else { return }
        downloadedArchive = nil
        stageArchive(file, downloaded: true)
    }

    @MainActor
    private func stageArchive(_ url: URL, downloaded: Bool) {
        isStagingInstall = true
        installError = nil
        installArchiveName = url.lastPathComponent
        Task {
            let client = HostActionClient()
            let accepted = await Task.detached(priority: .userInitiated) {
                defer { if downloaded { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } }
                return client.requestLocalInstall(from: url)
            }.value
            isStagingInstall = false
            if accepted {
                if client.canInstallInPlace {
                    localInstallReady = true
                } else {
                    needsHostReview = true
                }
            } else {
                localInstallFailed = true
            }
        }
    }

    @MainActor
    private func installArchive(choice: UUID? = nil) {
        installFraction = 0
        Task {
            let result = await HostActionClient().installStagedArchive(choice: choice) { fraction in
                installFraction = min(max(fraction, 0), 1)
            }
            installFraction = nil
            switch result {
            case .installed(let warning):
                await refresh()
                signingWarning = warning
            case .failed(let message):
                installError = message
                localInstallFailed = true
            case .choices(let options):
                installChoices = options
                showsInstallChoices = true
            case .hostReview:
                needsHostReview = true
            }
        }
    }

    private func appList(_ snapshot: AppRepository.Snapshot) -> [LCManagedApp] {
        guard !snapshot.usesAppListPresentation, snapshot.host.connection == .connected else { return snapshot.apps }
        let visibleIDs = Set(snapshot.apps.map(\.id))
        return snapshot.apps + (lockedPreviews ?? []).filter { !visibleIDs.contains($0.id) }
    }

    @ViewBuilder
    private func appsSection(_ snapshot: AppRepository.Snapshot) -> some View {
        let supportsProtection = snapshot.host.connection == .connected && HostActionClient().canManageProtectedApps
        let catalog = appList(snapshot)
        let apps = sortMode.sort(AppRepository.filter(catalog, query: query), customOrder: customOrder)
        let protectedMatches = protectedApps.map {
            sortMode.sort(AppRepository.filter($0, query: query), customOrder: customOrder)
        }
        if apps.isEmpty && protectedMatches?.isEmpty != false {
            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No apps available." : "No matching apps.")
                .foregroundStyle(.secondary)
        }
        ForEach(apps) { app in
            if app.isLocked {
                if let authorized = protectedApps?.first(where: { $0.id == app.id && $0.bundleIdentifier == app.bundleIdentifier }) {
                    protectedCard(authorized)
                } else {
                    lockedPreviewCard(app)
                }
            } else {
                visibleAppCard(app, connection: snapshot.host.connection, supportsProtection: supportsProtection)
            }
        }
        if supportsProtection {
            let previewIDs = Set(catalog.filter(\.isLocked).map(\.id))
            protectionSection(publicCount: apps.count, matches: protectedMatches?.filter { !previewIDs.contains($0.id) })
        } else if !apps.isEmpty {
            Text("Apps: \(apps.count)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if snapshot.host.connection == .connected && !HostActionClient().canSwitchGuest {
            Text("Opening apps requires the LiveContainer Guest switching bridge.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func visibleAppCard(_ app: LCManagedApp, connection: HostInfo.Connection, supportsProtection: Bool) -> some View {
            AppArtworkLoader(app: app) { image, tint in
                HStack(spacing: 12) {
                    detailsLink(app, image: image, isDemo: connection == .demo)
                    if connection == .connected,
                       app.bundleIdentifier != Bundle.main.bundleIdentifier,
                       HostActionClient().canSwitchGuest {
                        Button {
                            run(app)
                        } label: {
                            Image(systemName: "play.fill")
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.borderedProminent)
                        .clipShape(Circle())
                        .disabled(installFraction != nil || launchInProgress)
                        .accessibilityLabel("Run \(app.name)")
                        .accessibilityIdentifier("run-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
                    }
                }
                .padding(12)
                .background(tint?.opacity(0.5) ?? .clear, in: RoundedRectangle(cornerRadius: 22))
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
            }
            .contextMenu {
                if supportsProtection && app.bundleIdentifier != Bundle.main.bundleIdentifier {
                    Button { protect(.lock, app: app) } label: {
                        Label("Lock App", systemImage: "lock")
                    }
                    Button { protect(.hide, app: app) } label: {
                        Label("Hide App", systemImage: "eye.slash")
                    }
                }
                if app.containers.count > 1 {
                    Menu("Containers") {
                        ForEach(app.containers) { container in
                            Button {
                                chosenContainers[app.id] = container.id
                            } label: {
                                if selectedContainer(for: app)?.id == container.id {
                                    Label(container.name, systemImage: "checkmark")
                                } else {
                                    Text(container.name)
                                }
                            }
                        }
                    }
                }
                if connection == .connected, let container = selectedContainer(for: app) {
                    OpenDataFolderButton(app: app, container: container, failed: $failedOpenDataFolder)
                }
                if connection == .connected {
                    homeScreenMenu(for: app)
                }
                if connection == .connected, app.id.scope == .private,
                   app.bundleIdentifier != Bundle.main.bundleIdentifier, HostActionClient().canUninstallApps {
                    Button(role: .destructive) {
                        Task { await uninstall(app) }
                    } label: {
                        Label("Uninstall", systemImage: "trash")
                    }
                    .disabled(isUninstalling || isStagingInstall || installFraction != nil)
                }
            }
    }

    private func lockedPreviewCard(_ app: LCManagedApp) -> some View {
        AppArtworkLoader(app: app) { image, tint in
            HStack(spacing: 12) {
                Button(action: showProtectedApps) { appLabel(app, image: image) }
                    .buttonStyle(.plain)
                if HostActionClient().canLaunchProtectedApps {
                    Button {
                        openProtection(launching: app)
                    } label: {
                        Image(systemName: "play.fill").frame(width: 28, height: 28)
                    }
                    .buttonStyle(.borderedProminent)
                    .clipShape(Circle())
                    .accessibilityLabel("Run \(app.name)")
                    .accessibilityIdentifier("run-locked-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
                }
            }
            .padding(12)
            .background(tint?.opacity(0.5) ?? .clear, in: RoundedRectangle(cornerRadius: 22))
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
            .disabled(updatingProtection || launchInProgress || closingProtection)
        }
    }

    @ViewBuilder
    private func protectionSection(publicCount: Int, matches: [LCManagedApp]?) -> some View {
        if let matches, protectionTarget == nil {
            protectedRows("Hidden Apps", apps: matches.filter(\.isHidden))
            protectedRows("Locked Apps", apps: matches.filter { !$0.isHidden })
            if protectedApps?.isEmpty == true && publicCount > 0 {
                Text("No hidden or locked apps.").foregroundStyle(.secondary)
            }
            Button("Conceal Protected Apps", action: closeProtection)
            appCount(publicCount + matches.count)
        } else if let hiddenPlaceholderCount {
            if strictHiding != true && hiddenPlaceholderCount > 0 {
                hiddenAppPlaceholders(count: hiddenPlaceholderCount)
            }
            appCount(publicCount)
                .onTapGesture(count: 3, perform: showProtectedApps)
                .accessibilityAction(named: Text("Protected Apps"), showProtectedApps)
            if protectionTarget != nil && protectedApps != nil {
                Button("Conceal Protected Apps", action: closeProtection)
            }
        } else {
            Button(action: showProtectedApps) {
                Label("Protected Apps", systemImage: "lock.shield")
            }
            .disabled(updatingProtection || protectionSessionID != nil || closingProtection)
        }
    }

    private func appCount(_ count: Int) -> some View {
        Text("Apps: \(count)")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("protected-app-count")
    }

    @ViewBuilder
    private func protectedRows(_ title: LocalizedStringKey, apps: [LCManagedApp]) -> some View {
        if !apps.isEmpty {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                ForEach(apps) { app in
                    protectedCard(app)
                }
            }
            .privacySensitive()
        }
    }

    private func protectedCard(_ app: LCManagedApp) -> some View {
        let actions = HostActionClient()
        return AppArtworkLoader(app: app) { image, tint in
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 8) {
                    if actions.canLaunchProtectedApps {
                        Button("Run") { run(app) }
                        if app.containers.count > 1 {
                            Menu("Run in Data Container") {
                                ForEach(app.containers) { container in
                                    Button(container.name) {
                                        chosenContainers[app.id] = container.id
                                        run(app)
                                    }
                                }
                            }
                        }
                    }
                    if actions.canEditProtectedLaunchPreferences {
                        Button("Launch Settings") { protectedSettingsApp = app }
                    }
                    if app.isHidden {
                        Button("Unhide App") { protect(.unhide, app: app) }
                    } else {
                        Button("Hide App") { protect(.hide, app: app) }
                    }
                    Button("Unlock App") { protect(.unlock, app: app) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .buttonStyle(.borderless)
                .padding(.top, 8)
                .disabled(updatingProtection || launchInProgress)
            } label: {
                appLabel(app, image: image)
            }
            .padding(12)
            .background(tint?.opacity(0.5) ?? .clear, in: RoundedRectangle(cornerRadius: 22))
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
        }
        .privacySensitive()
    }

    private func hiddenAppPlaceholders(count: Int) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            Text("Hidden Apps")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(0..<count, id: \.self) { _ in
                Button(action: showProtectedApps) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 12)
                            .frame(width: 60, height: 60)
                        VStack(alignment: .leading, spacing: 6) {
                            RoundedRectangle(cornerRadius: 4).frame(width: 95, height: 14)
                            RoundedRectangle(cornerRadius: 4).frame(width: 125, height: 10)
                        }
                        Spacer(minLength: 0)
                        Capsule().frame(width: 40, height: 28)
                    }
                    .foregroundStyle(.secondary.opacity(0.25))
                    .padding(12)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
                    .accessibilityHidden(true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Unlock Hidden Apps")
                .disabled(updatingProtection || protectionSessionID != nil || closingProtection)
            }
        }
    }

    private func showProtectedApps() {
        openProtection()
    }

    private func openProtection(launching app: LCManagedApp? = nil) {
        guard !updatingProtection, !closingProtection, isSelected else { return }
        if let session = protectionSessionID {
            guard protectedApps != nil, app != nil || protectionTarget != nil else { return }
            Task {
                let apps = await HostActionClient().protectedApps(authenticate: false)
                guard protectionSessionID == session else { return }
                await acceptProtection(apps, launching: app)
            }
            return
        }
        let session = UUID()
        protectionSessionID = session
        protectionTarget = app?.id
        Task {
            let apps = await HostActionClient().protectedApps()
            guard protectionSessionID == session else { return }
            await acceptProtection(apps, launching: app)
        }
    }

    private func acceptProtection(_ apps: [LCManagedApp]?, launching app: LCManagedApp?) async {
        guard let apps else {
            closeProtection()
            return
        }
        protectionTarget = app?.id
        if let app {
            guard let authorized = apps.first(where: {
                $0.id == app.id && $0.bundleIdentifier == app.bundleIdentifier && $0.isLocked && !$0.isHidden
            }) else {
                closeProtection()
                await refresh()
                return
            }
            protectedApps = [authorized]
            run(authorized)
        } else {
            protectedApps = apps
        }
    }

    private func closeProtection() {
        guard protectionSessionID != nil else { return }
        protectionSessionID = nil
        protectionTarget = nil
        for app in protectedApps ?? [] {
            chosenContainers.removeValue(forKey: app.id)
        }
        protectedApps = nil
        protectedSettingsApp = nil
        closingProtection = true
        Task {
            await HostActionClient().closeProtectionSession()
            closingProtection = false
        }
    }

    private func protect(_ action: HostProtectionAction, app: LCManagedApp) {
        guard !updatingProtection, !closingProtection, protectionSessionID == nil || protectedApps != nil else { return }
        updatingProtection = true
        Task {
            defer { updatingProtection = false }
            let actions = HostActionClient()
            let changed = await actions.updateProtection(action, for: app)
            if protectedApps == nil {
                await actions.closeProtectionSession()
            }
            protectionFailed = !changed
            if changed {
                if action == .hide {
                    lockedPreviews?.removeAll { $0.id == app.id }
                }
                await refresh()
            }
        }
    }

    @ViewBuilder
    private func homeScreenMenu(for app: LCManagedApp) -> some View {
        let host = HostActionClient()
        if host.canCopyLaunchURL || host.canExportHomeScreenItems {
            Menu {
                if host.canCopyLaunchURL {
                    Button {
                        if let url = host.launchURL(for: app, container: selectedContainer(for: app)) {
                            UIPasteboard.general.string = url.absoluteString
                        } else {
                            failedCopyLaunchURL = true
                        }
                    } label: {
                        Label("Copy Launch URL", systemImage: "link")
                    }
                }
                if host.canExportHomeScreenItems {
                    Button { selectShortcutIconStyle(for: .icon, app: app) } label: {
                        Label("Save App Icon", systemImage: "square.and.arrow.down")
                    }
                    Button { selectShortcutIconStyle(for: .profile, app: app) } label: {
                        Label("Create App Clip", systemImage: "appclip")
                    }
                }
            } label: {
                Label("Add to Home Screen", systemImage: "plus.app")
            }
        }
    }

    private func selectShortcutIconStyle(for item: HostActionClient.HomeScreenItem, app: LCManagedApp) {
        let request = HomeScreenRequest(item: item, app: app, container: selectedContainer(for: app))
        if #available(iOS 18, *) {
            homeScreenRequest = request
            showsIconStyle = true
        } else {
            exportHomeScreenItem(request, style: .light)
        }
    }

    private func exportHomeScreenItem(_ request: HomeScreenRequest, style: HostActionClient.ShortcutIconStyle) {
        homeScreenRequest = nil
        guard let data = HostActionClient().homeScreenItem(request.item, style: style,
                                                        for: request.app, container: request.container) else {
            failedHomeScreenItem = true
            return
        }
        switch request.item {
        case .icon:
            iconDocument = AppIconDocument(data: data)
            iconFilename = request.app.name.replacingOccurrences(of: "/", with: "_") + " Icon"
            showsIconExporter = true
        case .profile:
            guard let url = URL(string: "data:application/x-apple-aspen-config;base64,\(data.base64EncodedString())") else {
                failedHomeScreenItem = true
                return
            }
            webClipURL = url
            showsWebClipInstaller = true
        }
    }

    @MainActor
    private func uninstall(_ app: LCManagedApp) async {
        guard !isUninstalling else { return }
        isUninstalling = true
        defer { isUninstalling = false }
        guard let deleteData = await UninstallReview.deleteData(for: app) else { return }
        let result = await Task.detached(priority: .userInitiated) {
            HostActionClient().uninstall(app, deleteData: deleteData)
        }.value
        switch result {
        case .deleted:
            chosenContainers.removeValue(forKey: app.id)
        case .cleanupPending:
            chosenContainers.removeValue(forKey: app.id)
            uninstallResult = "The app was removed, but LiveContainer could not finish cleaning up all requested data."
        case .refused:
            uninstallResult = "LiveContainer could not safely uninstall this copy. Refresh the app list, stop the app if it is running, or try keeping its data."
        }
        await refresh()
    }

    @ViewBuilder
    private func detailsLink(_ app: LCManagedApp, image: UIImage?, isDemo: Bool) -> some View {
        Group {
            if #available(iOS 16, *) {
                NavigationLink(value: app) { appLabel(app, image: image) }
            } else {
                NavigationLink {
                    details(for: app, isDemo: isDemo)
                } label: {
                    appLabel(app, image: image)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func details(for app: LCManagedApp, isDemo: Bool) -> some View {
        let current = snapshot?.apps.first { $0.id == app.id && $0.bundleIdentifier == app.bundleIdentifier }
        return AppDetailView(app: current ?? app, isDemo: isDemo, reload: refresh)
    }

    private func appLabel(_ app: LCManagedApp, image: UIImage?) -> some View {
        HStack(spacing: 12) {
            AppArtworkView(image: image)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(app.name).font(.headline)
                    if app.isLocked && !app.isHidden {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .accessibilityLabel("Locked")
                    }
                    if app.is32Bit {
                        badge("32-bit", color: .blue)
                    } else if app.needsJIT {
                        badge("JIT", color: .purple)
                    }
                }
                if let remark = app.remark {
                    Text(remark)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text("\(app.id.scope.rawValue) · \(app.version)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let container = selectedContainer(for: app) {
                    Text(container.name)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(Rectangle())
        .accessibilityIdentifier("\(app.isHidden || app.isLocked ? "protected-app" : "app")-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
    }

    private func badge(_ title: LocalizedStringKey, color: Color) -> some View {
        Text(title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
    }

    @MainActor
    private func run(_ app: LCManagedApp) {
        guard !launchInProgress else { return }
        launchInProgress = true
        let container = selectedContainer(for: app)
        Task {
            defer { launchInProgress = false }
            acceptLaunch(await HostActionClient().launchGuest(app, container: container,
                                                              supportsNativeWindows: openNativeGuestWindow != nil))
            openRedirectedURLAfterLaunch()
        }
    }

    @MainActor
    private func openRedirectedURL() {
        guard isSelected, !launchInProgress, let url = redirectedURL else { return }
        redirectedURL = nil
        let actions = HostActionClient()
        if actions.dispatchLauncherURL(url) { return }
        if actions.canInstallLocalArchive, let archive = incomingArchiveURL(url) {
            guard !isStagingInstall, installFraction == nil, !localInstallReady, !showsInstallChoices, !needsHostReview else { return }
            if archive.isFileURL {
                guard ["ipa", "tipa"].contains(archive.pathExtension.lowercased()) else { return }
                stageArchive(archive, downloaded: false)
            } else {
                sourceInstallURL = archive
            }
            return
        }
        launchInProgress = true
        Task {
            if let result = await actions.launchRedirectedGuest(url, supportsNativeWindows: openNativeGuestWindow != nil) {
                acceptLaunch(result)
            }
            openRedirectedURLAfterLaunch()
        }
    }

    private func incomingArchiveURL(_ url: URL) -> URL? {
        if url.isFileURL { return url }
        guard url.scheme?.lowercased() == "livecontainer", url.host?.lowercased() == "install",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "url" })?.value, address.utf8.count <= 8192 else { return nil }
        return URL(string: address)
    }

    @MainActor
    private func openRedirectedURLAfterLaunch() {
        launchInProgress = false
        openRedirectedURL()
    }

    @MainActor
    private func acceptLaunch(_ result: HostActionClient.GuestLaunchResult) {
        switch result {
        case .nativeWindow(let ticket):
            openNativeGuestWindow?(ticket)
        case .refused(let error):
            launchError = error
            failedSwitch = true
        case .opened:
            break
        }
    }

    private func selectedContainer(for app: LCManagedApp) -> LCAppContainer? {
        let selectedID = chosenContainers[app.id]
        return app.containers.first { $0.id == selectedID } ??
            app.containers.first { $0.id == app.defaultContainerID }
    }

    private func message(for connection: HostInfo.Connection) -> String {
        switch connection {
        case .disconnected: "Disconnected"
        case .unsupported: "LiveContainer runtime hints detected"
        case .connected: "Connected to LiveContainer"
        case .demo: "Demo mode · Sample data"
        }
    }

    @MainActor
    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        let updated = await repository.refreshAppList()
        if !Task.isCancelled {
            snapshot = updated
            if updated.host.connection == .connected, scenePhase == .active {
                HostActionClient().markLauncherReady()
            }
            if updated.host.connection != .connected {
                closeProtection()
            } else if let session = protectionSessionID, protectedApps != nil {
                let current = await HostActionClient().protectedApps(authenticate: false)
                if protectionSessionID == session {
                    protectedApps = current.map { apps in
                        guard let protectionTarget else { return apps }
                        return apps.filter { $0.id == protectionTarget && !$0.isHidden }
                    }
                    if current == nil { closeProtection() }
                }
            }
            await refreshHiddenAppPresentation()
        }
    }

    @MainActor
    private func refreshHiddenAppPresentation() async {
        let request = UUID()
        hiddenPresentationRequest = request
        guard let snapshot, snapshot.host.connection == .connected else {
            hiddenPlaceholderCount = nil
            lockedPreviews = nil
            return
        }
        let needsLegacyPreviews = !snapshot.usesAppListPresentation
        let presentation = await Task.detached {
            let host = HostActionClient()
            return (host.hiddenAppPlaceholderCount(), needsLegacyPreviews ? host.lockedAppPreviews() : nil)
        }.value
        if !Task.isCancelled && request == hiddenPresentationRequest {
            (hiddenPlaceholderCount, lockedPreviews) = presentation
        }
    }
}
