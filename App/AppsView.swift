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
    let isSecondaryHost: Bool
    let switchMode: () -> Void
    @State private var snapshot: AppRepository.Snapshot?
    @State private var query = ""
    @State private var refreshRequest: UUID?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.hostInterface) private var hostInterface
    @State private var showsHost = false
    @State private var showsHelp = false
    @State private var sideStoreIcon: UIImage?
    @State private var showsInstall = false
    @State private var presentedInstallURL: URL?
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
    @State private var hostSort: HostAppSort?
    @State private var sortingFailed = false
    @State private var showsOpenLink = false
    @State private var invalidOpenLink = false
    @State private var showsPrimaryHostNotice = false
    @State private var browserAddress: GuestLinkBrowser.Address?
    @State private var pendingBrowserLink: GuestLinkBrowser.Link?
    @State private var failedSwitch = false
    @State private var launchInProgress = false
    @State private var showsClassicRestart = false
    @State private var pendingClassicRestart: (@MainActor (Bool) async -> HostActionClient.GuestLaunchResult?)?
    @State private var showsClassicJIT = false
    @State private var classicJITTicket: String?
    @State private var runClassicWithoutJIT = false
    @State private var currentLaunch: AppLaunch?
    @State private var launchError: String?
    @State private var appDetailsPath: [LCManagedApp] = []
    @State private var legacyAppDetails: LCManagedApp?
    @State private var movedDetails: (app: LCAppID, destination: LCAppID)?
    @State private var protectedApps: [LCManagedApp]?
    @State private var lockedPreviews: [LCManagedApp]?
    @State private var protectionSessionID: UUID?
    @State private var protectionTarget: LCAppID?
    @State private var newlyLockedSettingsApp: LCManagedApp?
    @State private var closingProtection = false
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

    private struct AppLaunch {
        let id = UUID()
        let appID: LCAppID
        var signingProgress: Double?
    }

    private var sortMode: AppSortOrder {
        if let hostSort { return hostSort.mode }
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

    private var sortableHiddenApps: [LCManagedApp] {
        guard protectionTarget == nil else { return [] }
        return protectedApps?.filter(\.isHidden) ?? []
    }

    private func sorted(_ apps: [LCManagedApp], mode: AppSortOrder? = nil) -> [LCManagedApp] {
        hostSort?.sort(apps, mode: mode) ?? (mode ?? sortMode).sort(apps, customOrder: customOrder)
    }

    private func reloadSort() {
        hostSort = snapshot?.host.connection == .connected
            ? HostActionClient().appSort(includeHidden: !sortableHiddenApps.isEmpty) : nil
    }

    private func setSort(_ mode: AppSortOrder, orderedApps: [LCManagedApp]? = nil) {
        if hostSort != nil {
            guard let updated = HostActionClient().appSort(mode: mode, orderedApps: orderedApps,
                                                           includeHidden: !sortableHiddenApps.isEmpty) else {
                sortingFailed = true
                return
            }
            hostSort = updated
        } else {
            savedSortMode = mode.rawValue
            if let orderedApps, let data = try? JSONEncoder().encode(orderedApps.map(AppSortOrder.customIdentifier(for:))) {
                savedCustomOrder = data
            }
        }
        if mode == .custom && orderedApps == nil { showsCustomSort = true }
    }

    var body: some View {
        Group {
            if #available(iOS 16, *) {
                NavigationStack(path: $appDetailsPath) {
                    screen.navigationDestination(for: LCManagedApp.self) { app in
                        details(for: app, isDemo: snapshot?.host.connection == .demo)
                    }
                }
            } else {
                NavigationView {
                    screen.background {
                        NavigationLink(isActive: Binding(
                            get: { legacyAppDetails != nil },
                            set: { if !$0 { legacyAppDetails = nil } }
                        )) {
                            if let app = legacyAppDetails {
                                details(for: app, isDemo: false)
                            }
                        } label: {
                            EmptyView()
                        }
                        .hidden()
                    }
                }
                    .navigationViewStyle(.stack)
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .background { closeProtection() }
            if phase == .active, snapshot?.host.connection == .connected {
                HostActionClient().markLauncherReady()
                reloadSort()
            }
        }
        .onChange(of: isSelected) { selected in
            if selected { openRedirectedURL() } else { closeProtection() }
        }
        .onChange(of: redirectedURL) { _ in openRedirectedURL() }
        .onChange(of: appDetailsPath.isEmpty && legacyAppDetails == nil) { closed in
            if closed {
                movedDetails = nil
                closeNewlyLockedSettings()
                if protectionTarget != nil { closeProtection() }
            }
        }
        .onAppear { openRedirectedURL() }
        .onDisappear {
            closeProtection()
        }
        .alert("Error", isPresented: $protectionFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("LiveContainer declined the change. Check the current settings and try again.")
        }
    }

    private var appList: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                if let installFraction {
                    ProgressView("Installing \(installArchiveName)…", value: installFraction)
                }
                if let snapshot {
                    if snapshot.host.connection != .connected {
                        Text(message(for: snapshot.host.connection))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("connection-message")
                    }
                    if let error = snapshot.error {
                        Text(error == .disconnected ? "No compatible host is connected." : "The host cannot supply a filtered app list.")
                            .multilineTextAlignment(.center)
                    } else {
                        appsSection(snapshot)
                        if isSecondaryHost && snapshot.host.connection == .connected {
                            Text("Manage apps in the primary LiveContainer")
                                .foregroundStyle(.gray)
                                .padding()
                        }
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
                if isSecondaryHost {
                    showsPrimaryHostNotice = true
                } else if !showsInstall && !showsFilePicker && !isStagingInstall && installFraction == nil &&
                    !localInstallReady && !showsInstallChoices && !needsHostReview {
                    presentedInstallURL = sourceInstallURL
                    showsInstall = true
                }
                sourceInstallURL = nil
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if !isSecondaryHost && snapshot?.host.connection == .connected && HostActionClient().isAvailable {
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
            ToolbarItem(placement: .navigationBarLeading) {
                if snapshot?.host.connection == .connected {
                    if HostActionClient().hasBuiltInSideStore {
                        sideStoreButton
                    } else {
                        Button {
                            showsHelp = true
                        } label: {
                            Label("Help", systemImage: "questionmark")
                        }
                        .accessibilityIdentifier("apps-help")
                    }
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if snapshot?.host.connection == .connected {
                    if HostActionClient().canOpenManualGuestLinks {
                        Button { showsOpenLink = true } label: {
                            Label("Open Link", systemImage: "link")
                        }
                        .accessibilityIdentifier("open-guest-link")
                        .disabled(launchInProgress)
                    }
                } else {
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
                }
                Menu {
                    Picker("Sort by", selection: Binding(get: { sortMode }, set: { setSort($0) })) {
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

    private var sideStoreButton: some View {
        Button {
            performLaunch { restartConfirmed in
                HostActionClient().launchBuiltInSideStore(restartConfirmed: restartConfirmed)
            }
        } label: {
            if let sideStoreIcon {
                AppArtworkView(image: sideStoreIcon, size: UIFont.preferredFont(forTextStyle: .body).lineHeight)
            } else {
                Image(systemName: "shippingbox")
            }
        }
        .accessibilityLabel("SideStore")
        .accessibilityIdentifier("apps-built-in-sidestore")
        .disabled(launchInProgress || isStagingInstall || installFraction != nil)
        .task(id: hostInterface.darkAppIcons ?? (colorScheme == .dark)) {
            let dark = hostInterface.darkAppIcons ?? (colorScheme == .dark)
            sideStoreIcon = HostActionClient().builtInSideStoreIcon(dark: dark).flatMap { UIImage(data: $0) }
        }
    }

    private var appListWithHomeScreenActions: some View {
        appList
            .alert("Couldn’t Copy Launch URL", isPresented: $failedCopyLaunchURL) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Refresh the app list and check that the selected copy and container are still available.")
            }
            .alert("Please select an icon style", isPresented: $showsIconStyle, presenting: homeScreenRequest) { request in
                ForEach(HostActionClient.ShortcutIconStyle.allCases, id: \.self) { style in
                    Button(iconStyleTitle(style)) { exportHomeScreenItem(request, style: style) }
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
                if let webClipURL { SafariSheet(url: webClipURL).ignoresSafeArea() }
            }
    }

    private var screen: some View {
        appListWithHomeScreenActions
        .modifier(OpenLinkPrompt(isPresented: $showsOpenLink, submit: openLink))
        .alert("Error", isPresented: $invalidOpenLink) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The input url is invalid. Please check and try again")
        }
        .alert("Error", isPresented: $showsPrimaryHostNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Manage apps in the primary LiveContainer")
        }
        .fullScreenCover(item: $browserAddress, onDismiss: followBrowserLink) { address in
            GuestLinkBrowser(address: address) { link in
                pendingBrowserLink = link
                browserAddress = nil
            }
        }
        .alert("Couldn’t Open App", isPresented: $failedSwitch) {
            Button("OK", role: .cancel) {}
        } message: {
            if let launchError {
                Text(verbatim: launchError)
            } else {
                Text("LiveContainer could not open this copy. Refresh the list or check for another app with the same install folder.")
            }
        }
        .alert("Run App", isPresented: $showsClassicRestart) {
            Button("Continue", role: .destructive) { finishClassicRestart(confirmed: true) }
            Button("Cancel", role: .cancel) { finishClassicRestart(confirmed: false) }
        } message: {
            Text("Some apps are running in multitask mode. Running this app will terminate those apps. Continue?")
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
        .sheet(isPresented: $showsHelp) {
            if let url = URL(string: "https://livecontainer.github.io/docs/faq") {
                SafariSheet(url: url).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showsClassicJIT, onDismiss: finishClassicJIT) {
            if #available(iOS 16, *), let classicJITTicket {
                ClassicJITSheet(ticket: classicJITTicket) { run in
                    runClassicWithoutJIT = run
                    showsClassicJIT = false
                }
            }
        }
        .sheet(isPresented: $showsInstall, onDismiss: downloadSheetDidDismiss) {
            InstallURLView(initialURL: presentedInstallURL) { file in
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
            CustomAppSortView(apps: sorted(snapshot.map(appList) ?? [], mode: .custom),
                              hiddenApps: sorted(sortableHiddenApps, mode: .custom),
                              selectedContainer: selectedContainer(for:)) { apps in
                setSort(.custom, orderedApps: apps)
            }
        }
        .alert("Couldn’t Save Sort Order", isPresented: $sortingFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The LiveContainer app list changed. Refresh the list and try again.")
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
        let wasRequested = presentedInstallURL != nil
        presentedInstallURL = nil
        guard let file = downloadedArchive else { return }
        downloadedArchive = nil
        stageArchive(file, downloaded: true, installImmediately: wasRequested)
    }

    @MainActor
    private func stageArchive(_ url: URL, downloaded: Bool, installImmediately: Bool = false) {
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
                    if installImmediately {
                        installArchive()
                    } else {
                        localInstallReady = true
                    }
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
        let apps = sorted(AppRepository.filter(catalog, query: query))
        let protectedMatches = protectedApps.map {
            sorted(AppRepository.filter($0, query: query))
        }
        if snapshot.host.connection != .connected && apps.isEmpty && protectedMatches?.isEmpty != false {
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
                visibleAppCard(app, connection: snapshot.host.connection)
            }
        }
        if supportsProtection {
            let previewIDs = Set(catalog.filter(\.isLocked).map(\.id))
            protectionSection(publicCount: apps.count, matches: protectedMatches?.filter { !previewIDs.contains($0.id) })
        } else if snapshot.host.connection == .connected || !apps.isEmpty {
            appCount(apps.count)
        }
        if snapshot.host.connection == .connected && !HostActionClient().canSwitchGuest {
            Text("Opening apps requires the LiveContainer Guest switching bridge.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func visibleAppCard(_ app: LCManagedApp, connection: HostInfo.Connection) -> some View {
            let isProtected = app.isLocked || app.isHidden
            let host = HostActionClient()
            let canRun = isProtected ? host.canLaunchProtectedApps : host.canSwitchGuest
            return AppArtworkLoader(app: app) { image, tint in
                HStack(spacing: 10) {
                    if connection == .connected {
                        appLabel(app, image: image, tint: tint)
                            .onTapGesture(count: 2) { openAppDetails(app) }
                            .accessibilityRemoveTraits(.isButton)
                            .accessibilityAction(named: Text("Settings")) { openAppDetails(app) }
                    } else {
                        detailsLink(app, image: image, tint: tint, isDemo: connection == .demo)
                    }
                    if connection == .connected,
                       app.bundleIdentifier != Bundle.main.bundleIdentifier,
                       canRun {
                        Button {
                            run(app)
                        } label: {
                            runLabel(for: app.id, tint: tint)
                        }
                        .buttonStyle(.plain)
                        .disabled(installFraction != nil || launchInProgress || updatingProtection || closingProtection)
                        .accessibilityLabel("Run \(app.name)")
                        .accessibilityIdentifier("\(isProtected ? "run-protected" : "run")-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 88)
                .background(bannerBackground(tint), in: RoundedRectangle(cornerRadius: 22))
            }
            .contextMenu {
                if app.containers.count > 1 {
                    Picker("Containers", selection: Binding(
                        get: { selectedContainer(for: app)?.id },
                        set: { chosenContainers[app.id] = $0 }
                    )) {
                        ForEach(app.containers) { container in
                            Text(container.name).tag(Optional(container.id))
                        }
                    }
                    .pickerStyle(.inline)
                }
                if connection == .connected {
                    Section(app.id.relativeBundleDirectory) {
                        if app.id.scope == .private, let container = selectedContainer(for: app) {
                            OpenDataFolderButton(app: app, container: container, failed: $failedOpenDataFolder)
                        }
                        if app.bundleIdentifier != Bundle.main.bundleIdentifier,
                           canRun,
                           let alternate = host.alternateLaunchUsesMultitask(for: app) {
                            alternateLaunchButton(multitask: alternate) {
                                run(app, multitaskOverride: alternate)
                            }
                        }
                        if !isProtected {
                            homeScreenMenu(for: app)
                        }
                        Button {
                            openAppDetails(app)
                        } label: {
                            Label("Settings", systemImage: "gear")
                        }
                        if !isProtected, app.id.scope == .private,
                           app.bundleIdentifier != Bundle.main.bundleIdentifier, host.canUninstallApps {
                            Button(role: .destructive) {
                                Task { await uninstall(app) }
                            } label: {
                                Label("Uninstall", systemImage: "trash")
                            }
                            .disabled(isUninstalling || isStagingInstall || installFraction != nil)
                        }
                    }
                }
            }
    }

    private func lockedPreviewCard(_ app: LCManagedApp) -> some View {
        let host = HostActionClient()
        let canRun = app.bundleIdentifier != Bundle.main.bundleIdentifier && host.canLaunchProtectedApps
        return AppArtworkLoader(app: app) { image, tint in
            HStack(spacing: 10) {
                appLabel(app, image: image, tint: tint)
                    .onTapGesture(count: 2) { openProtection(for: app) }
                    .accessibilityRemoveTraits(.isButton)
                    .accessibilityAction(named: Text("Settings")) { openProtection(for: app) }
                if canRun {
                    Button {
                        openProtection(for: app, action: .run(multitask: nil))
                    } label: {
                        runLabel(for: app.id, tint: tint)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Run \(app.name)")
                    .accessibilityIdentifier("run-locked-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 88)
            .background(bannerBackground(tint), in: RoundedRectangle(cornerRadius: 22))
            .disabled(updatingProtection || launchInProgress || closingProtection)
        }
        .contextMenu {
            Section(app.id.relativeBundleDirectory) {
                if canRun, let alternate = host.alternateLaunchUsesMultitask(for: app, lockedPreview: true) {
                    alternateLaunchButton(multitask: alternate) {
                        openProtection(for: app, action: .run(multitask: alternate))
                    }
                }
                Button {
                    openProtection(for: app)
                } label: {
                    Label("Settings", systemImage: "gear")
                }
            }
        }
    }

    private func alternateLaunchButton(multitask: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if multitask {
                Label("Multitask", systemImage: "macwindow.badge.plus")
            } else {
                Label("Run", systemImage: "play.fill")
            }
        }
        .disabled(installFraction != nil || launchInProgress || updatingProtection || closingProtection)
    }

    @ViewBuilder
    private func protectionSection(publicCount: Int, matches: [LCManagedApp]?) -> some View {
        if let matches, protectionTarget == nil {
            let hasHiddenApps = protectedApps?.contains(where: \.isHidden) == true
            if strictHiding == true || hasHiddenApps {
                protectedRows("Hidden Apps", apps: matches.filter(\.isHidden))
                if !hasHiddenApps {
                    Text("Hide app in app settings.").foregroundStyle(.gray)
                }
            }
            let locked = matches.filter { !$0.isHidden }
            if !locked.isEmpty {
                protectedRows("Locked Apps", apps: locked)
            }
            appCount(publicCount + matches.count)
                .accessibilityAction(named: Text("Conceal Protected Apps"), closeProtection)
        } else if let hiddenPlaceholderCount {
            if strictHiding != true && hiddenPlaceholderCount > 0 {
                hiddenAppPlaceholders(count: hiddenPlaceholderCount)
            }
            appCount(publicCount)
                .onTapGesture(count: 3, perform: showProtectedApps)
                .accessibilityAction(named: Text("Protected Apps"), showProtectedApps)
        } else {
            Button(action: showProtectedApps) {
                Label("Protected Apps", systemImage: "lock.shield")
            }
            .disabled(updatingProtection || protectionSessionID != nil || closingProtection)
        }
    }

    private func appCount(_ count: Int) -> some View {
        let text: LocalizedStringKey
        if count == 0 && query.isEmpty {
            text = isSecondaryHost
                ? "Convert Apps to Shared Apps to Use Them in LiveContainer2"
                : "Press the Plus Button to Install Apps."
        } else {
            text = count == 1 ? "\(count) App in total" : "\(count) Apps in total"
        }
        return Text(text)
            .foregroundStyle(.gray)
            .accessibilityIdentifier("protected-app-count")
    }

    private func protectedRows(_ title: LocalizedStringKey, apps: [LCManagedApp]) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(apps) { app in
                protectedCard(app)
            }
        }
        .privacySensitive()
    }

    private func protectedCard(_ app: LCManagedApp) -> some View {
        visibleAppCard(app, connection: .connected)
            .privacySensitive()
    }

    private func hiddenAppPlaceholders(count: Int) -> some View {
        LazyVStack(alignment: .leading, spacing: 8) {
            Text("Hidden Apps")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            ForEach(0..<count, id: \.self) { _ in
                Button(action: showProtectedApps) {
                    HStack {
                        RoundedRectangle(cornerRadius: 12)
                            .frame(width: 60, height: 60)
                        VStack(alignment: .leading, spacing: 5) {
                            RoundedRectangle(cornerRadius: 4).frame(width: 100, height: 16)
                            RoundedRectangle(cornerRadius: 4).frame(width: 150, height: 12)
                            RoundedRectangle(cornerRadius: 4).frame(width: 120, height: 8)
                        }
                        Spacer()
                        Capsule().frame(width: 70, height: 32)
                    }
                    .foregroundStyle(.gray.opacity(0.3))
                    .padding()
                    .frame(height: 88)
                    .background(.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 22))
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

    private enum ProtectedCardAction {
        case settings
        case run(multitask: Bool?)
    }

    private func openProtection(for app: LCManagedApp? = nil, action: ProtectedCardAction = .settings) {
        guard !updatingProtection, !closingProtection, isSelected else { return }
        if let session = protectionSessionID {
            guard protectedApps != nil, app != nil || protectionTarget != nil else { return }
            Task {
                let apps = await HostActionClient().protectedApps(authenticate: false)
                guard protectionSessionID == session else { return }
                await acceptProtection(apps, target: app, action: action)
            }
            return
        }
        let session = UUID()
        protectionSessionID = session
        protectionTarget = app?.id
        Task {
            let apps = await HostActionClient().protectedApps()
            guard protectionSessionID == session else { return }
            await acceptProtection(apps, target: app, action: action)
        }
    }

    private func acceptProtection(_ apps: [LCManagedApp]?, target app: LCManagedApp?, action: ProtectedCardAction) async {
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
            switch action {
            case .run(let multitask):
                run(authorized, multitaskOverride: multitask)
            case .settings:
                openAppDetails(authorized)
            }
        } else {
            protectedApps = apps
            reloadSort()
        }
    }

    private func closeProtection() {
        if newlyLockedSettingsApp != nil {
            closeNewlyLockedSettings()
            closeAppDetails()
        }
        guard protectionSessionID != nil else { return }
        let protectedIDs = Set((protectedApps ?? []).map(\.id))
        if appDetailsPath.contains(where: { $0.isLocked || protectedIDs.contains(detailsID(for: $0)) }) ||
            legacyAppDetails.map({ $0.isLocked || protectedIDs.contains(detailsID(for: $0)) }) == true {
            closeAppDetails()
        }
        protectionSessionID = nil
        protectionTarget = nil
        for app in protectedApps ?? [] {
            chosenContainers.removeValue(forKey: app.id)
        }
        if protectedApps?.contains(where: \.isHidden) == true { showsCustomSort = false }
        protectedApps = nil
        reloadSort()
        closingProtection = true
        Task {
            await HostActionClient().closeProtectionSession()
            closingProtection = false
        }
    }

    private func closeNewlyLockedSettings() {
        guard let app = newlyLockedSettingsApp else { return }
        newlyLockedSettingsApp = nil
        Task { await HostActionClient().closeNewlyLockedAppSettings(for: app) }
    }

    private func isShowingSettings(for app: LCManagedApp) -> Bool {
        guard let openApp = appDetailsPath.last ?? legacyAppDetails else { return false }
        return detailsID(for: openApp) == app.id && openApp.bundleIdentifier == app.bundleIdentifier
    }

    private func protect(_ action: HostProtectionAction, app: LCManagedApp) {
        guard isShowingSettings(for: app),
              !updatingProtection, !closingProtection, protectionSessionID == nil || protectedApps != nil else { return }
        updatingProtection = true
        Task {
            defer { updatingProtection = false }
            let actions = HostActionClient()
            let result = await actions.changeProtection(action, for: app)
            if result == .changed && action == .lock && protectionSessionID == nil {
                if let updated = await actions.newlyLockedAppSettings(for: app),
                   scenePhase != .background, isSelected, isShowingSettings(for: app) {
                    newlyLockedSettingsApp = updated
                } else if let apps = await actions.protectedApps(authenticate: false),
                          let updated = apps.first(where: { $0.id == app.id && $0.bundleIdentifier == app.bundleIdentifier }),
                          scenePhase != .background, isSelected, isShowingSettings(for: app) {
                    protectionSessionID = UUID()
                    protectionTarget = app.id
                    protectedApps = [updated]
                } else if isShowingSettings(for: app) {
                    closeAppDetails()
                }
            }
            if protectionSessionID == nil && newlyLockedSettingsApp == nil {
                await actions.closeProtectionSession()
            }
            protectionFailed = result == .refused
            if result == .refused {
                await refresh(movingDetails: nil, replacesPendingRefresh: true)
            }
            if result == .changed {
                let changesVisibility = action == .hide || action == .unhide || (action == .unlock && app.isHidden)
                if changesVisibility && isShowingSettings(for: app) {
                    closeAppDetails()
                }
                if action == .hide {
                    lockedPreviews?.removeAll { $0.id == app.id }
                }
                await refresh(movingDetails: nil, replacesPendingRefresh: true)
                if action == .unlock || action == .hide {
                    closeNewlyLockedSettings()
                }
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

    private func iconStyleTitle(_ style: HostActionClient.ShortcutIconStyle) -> LocalizedStringKey {
        switch style {
        case .light: "Light"
        case .dark: "Dark"
        case .original: "Original"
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
    private func detailsLink(_ app: LCManagedApp, image: UIImage?, tint: Color?, isDemo: Bool) -> some View {
        Group {
            if #available(iOS 16, *) {
                NavigationLink(value: app) { appLabel(app, image: image, tint: tint) }
            } else {
                NavigationLink {
                    details(for: app, isDemo: isDemo)
                } label: {
                    appLabel(app, image: image, tint: tint)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func detailsID(for app: LCManagedApp) -> LCAppID {
        guard let movedDetails, movedDetails.app == app.id else { return app.id }
        return movedDetails.destination
    }

    @ViewBuilder
    private func details(for app: LCManagedApp, isDemo: Bool) -> some View {
        let currentID = detailsID(for: app)
        let matches: (LCManagedApp) -> Bool = { $0.id == currentID && $0.bundleIdentifier == app.bundleIdentifier }
        let scoped = newlyLockedSettingsApp.flatMap { matches($0) ? $0 : nil }
        let current = scoped ?? protectedApps?.first(where: matches) ??
            snapshot?.apps.first(where: { !$0.isLocked && matches($0) })
        if let displayed = current ?? (snapshot == nil || isDemo ? app : nil) {
            AppDetailView(app: displayed, isDemo: isDemo, reload: refresh, updatingProtection: updatingProtection,
                          canProtect: !isDemo && displayed.bundleIdentifier != Bundle.main.bundleIdentifier &&
                            HostActionClient().canManageProtectedApps,
                          updateProtection: protect, defaultContainerDidChange: { app, container in
                              if let selected = chosenContainers[app.id], selected == app.defaultContainerID {
                                  chosenContainers[app.id] = container.id
                              }
                          }, moveDidFinish: { destination in
                              guard let destinationID = LCAppID(scope: destination, relativeBundleDirectory: app.id.relativeBundleDirectory) else {
                                  return
                              }
                              chosenContainers[destinationID] = chosenContainers.removeValue(forKey: displayed.id)
                              await refresh(movingDetails: (app.id, destinationID))
                          })
                .privacySensitive(displayed.isHidden || displayed.isLocked)
        }
    }

    private func openAppDetails(_ app: LCManagedApp) {
        if #available(iOS 16, *) {
            appDetailsPath.append(app)
        } else {
            legacyAppDetails = app
        }
    }

    private func closeAppDetails() {
        appDetailsPath.removeAll()
        legacyAppDetails = nil
    }

    private func appLabel(_ app: LCManagedApp, image: UIImage?, tint: Color?) -> some View {
        let detailColor = bannerDetailColor(tint ?? Self.runAccent)
        return HStack(spacing: 10) {
            AppArtworkView(image: image, size: 60)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(app.name).font(.system(size: 16, weight: .bold))
                        .lineLimit(1)
                    if app.id.scope == .shared {
                        badge("Shared App", color: Color(red: 242.0 / 255, green: 153.0 / 255, blue: 16.0 / 255)) {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                        }
                    }
                    if app.is32Bit {
                        badge("32-bit", color: Color(red: 0.4, green: 0.8, blue: 1)) {
                            Text("32")
                        }
                    } else if app.needsJIT {
                        badge("Requires JIT", color: Color(red: 130.0 / 255, green: 82.0 / 255, blue: 190.0 / 255)) {
                            Image(systemName: "bolt.fill")
                        }
                    }
                    if app.isLocked && !app.isHidden {
                        badge("Locked", color: Color(red: 242.0 / 255, green: 153.0 / 255, blue: 16.0 / 255)) {
                            Image(systemName: "lock.fill")
                        }
                    }
                }
                Text("\(app.version) - \(app.bundleIdentifier)")
                    .font(.system(size: 12))
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
                if let remark = app.remark, !remark.isEmpty {
                    Text(remark)
                        .font(.system(size: 10))
                        .foregroundStyle(detailColor.opacity(0.8))
                        .lineLimit(1)
                }
                (selectedContainer(for: app).map { Text(verbatim: $0.name) } ?? Text("Data folder not created yet"))
                    .font(.system(size: 8))
                    .foregroundStyle(detailColor)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .accessibilityIdentifier("\(app.isHidden || app.isLocked ? "protected-app" : "app")-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
    }

    private static let runAccent = Color(red: 0.4, green: 177.0 / 255, blue: 1)

    private func bannerBackground(_ tint: Color?) -> Color {
        if let tint { return tint.opacity(0.5) }
        return colorScheme == .dark
            ? Color(red: 26.0 / 255, green: 63.0 / 255, blue: 0.4)
            : Color(red: 236.0 / 255, green: 245.0 / 255, blue: 1)
    }

    private func bannerDetailColor(_ tint: Color) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: colorScheme == .dark ? .dark : .light)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        UIColor(tint).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: nil)
        var background: CGFloat = 0
        UIColor.systemBackground.resolvedColor(with: traits).getWhite(&background, alpha: nil)
        red = (red + background) / 2
        green = (green + background) / 2
        blue = (blue + background) / 2
        let luminance = 0.2126 * red + 0.7152 * green + 0.0722 * blue
        let offset = luminance < 0.5 ? 0.4 : -0.4
        return Color(red: min(max(red + offset, 0), 1),
                     green: min(max(green + offset, 0), 1),
                     blue: min(max(blue + offset, 0), 1))
    }

    private func runLabel(for appID: LCAppID, tint: Color?) -> some View {
        let busy = currentLaunch?.appID == appID
        let signing = busy ? currentLaunch?.signingProgress : nil
        let color = tint ?? Self.runAccent
        return Group {
            if busy {
                ProgressView().tint(.white)
            } else {
                Text("Run")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.horizontal, 8)
            }
        }
        .frame(width: 70, height: 32)
        .background {
            if let signing {
                color.opacity(0.2)
                    .overlay(alignment: .leading) {
                        Circle().fill(color)
                            .frame(width: 140, height: 140)
                            .offset(x: (signing - 2) * 70)
                    }
                    .clipShape(Capsule())
            } else {
                Capsule().fill(color)
            }
        }
        .accessibilityValue(signing.map { Text($0, format: .percent.precision(.fractionLength(0))) } ?? Text(""))
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func badge<Content: View>(_ label: LocalizedStringKey, color: Color,
                                      @ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.system(size: 8))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(color, in: Circle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(label))
    }

    @MainActor
    private func run(_ app: LCManagedApp, multitaskOverride: Bool? = nil) {
        let container = selectedContainer(for: app)
        performLaunch { restartConfirmed in
            let launch = AppLaunch(appID: app.id)
            currentLaunch = launch
            defer { currentLaunch = nil }
            return await HostActionClient().launchGuest(app, container: container,
                                                        supportsNativeWindows: openNativeGuestWindow != nil,
                                                        multitaskOverride: multitaskOverride,
                                                        restartConfirmed: restartConfirmed) { fraction in
                guard currentLaunch?.id == launch.id else { return }
                currentLaunch?.signingProgress = fraction
            }
        }
    }

    @MainActor
    private func openLink(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        guard text.utf8.count <= 4096,
              let components = URLComponents(string: text),
              let url = components.scheme == nil ? URL(string: "https://\(text)") : components.url,
              let scheme = url.scheme?.lowercased(),
              !["http", "https"].contains(scheme) || url.host?.isEmpty == false else {
            invalidOpenLink = true
            return
        }
        if scheme == "http" || scheme == "https" {
            browserAddress = GuestLinkBrowser.Address(url: url)
        } else if scheme == "itms-services" {
            guard (try? IPAInstallRequest(url.absoluteString)) != nil else {
                invalidOpenLink = true
                return
            }
            sourceInstallURL = url
        } else {
            launchManualLink(url)
        }
    }

    @MainActor
    private func followBrowserLink() {
        guard let link = pendingBrowserLink else { return }
        pendingBrowserLink = nil
        if let identifiers = link.bundleIdentifiers {
            launchManualLink(link.url, bundleIdentifiers: identifiers)
        } else {
            openLink(link.url.absoluteString)
        }
    }

    @MainActor
    private func launchManualLink(_ url: URL, bundleIdentifiers: [String]? = nil) {
        performLaunch { restartConfirmed in
            await HostActionClient().launchRedirectedGuest(
                url, supportsNativeWindows: openNativeGuestWindow != nil, manual: true,
                associatedBundleIdentifiers: bundleIdentifiers, restartConfirmed: restartConfirmed
            )
        }
    }

    @MainActor
    private func openRedirectedURL() {
        guard isSelected, !launchInProgress, let url = redirectedURL else { return }
        redirectedURL = nil
        let actions = HostActionClient()
        if isSecondaryHost && (url.isFileURL || actions.matchesSourceLink(url) || actions.matchesInstallLink(url)) {
            showsPrimaryHostNotice = true
            return
        }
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
        performLaunch { restartConfirmed in
            await actions.launchRedirectedGuest(url, supportsNativeWindows: openNativeGuestWindow != nil,
                                                restartConfirmed: restartConfirmed)
        }
    }

    private func incomingArchiveURL(_ url: URL) -> URL? {
        if url.isFileURL { return url }
        guard HostActionClient().matchesInstallLink(url),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let address = items.first(where: { $0.name == "url" })?.value, address.utf8.count <= 8192 else { return nil }
        return URL(string: address)
    }

    @MainActor
    private func performLaunch(restartConfirmed: Bool = false,
                               _ request: @escaping @MainActor (Bool) async -> HostActionClient.GuestLaunchResult?) {
        guard !launchInProgress else { return }
        launchInProgress = true
        Task {
            if let result = await request(restartConfirmed) {
                if case .confirmRestart = result, !restartConfirmed {
                    pendingClassicRestart = request
                    showsClassicRestart = true
                    return
                }
                acceptLaunch(result)
            }
            openRedirectedURLAfterLaunch()
        }
    }

    @MainActor
    private func finishClassicRestart(confirmed: Bool) {
        guard let request = pendingClassicRestart else { return }
        pendingClassicRestart = nil
        if confirmed {
            launchInProgress = false
            performLaunch(restartConfirmed: true, request)
        } else {
            openRedirectedURLAfterLaunch()
        }
    }

    @MainActor
    private func openRedirectedURLAfterLaunch() {
        guard classicJITTicket == nil else { return }
        launchInProgress = false
        openRedirectedURL()
    }

    @MainActor
    private func finishClassicJIT() {
        guard let ticket = classicJITTicket else { return }
        classicJITTicket = nil
        let run = runClassicWithoutJIT
        runClassicWithoutJIT = false
        if !HostActionClient().finishClassicJIT(ticket, run: run) && run {
            acceptLaunch(.refused("LiveContainer could not start the selected app."))
        }
        if run {
            launchInProgress = false
        } else {
            openRedirectedURLAfterLaunch()
        }
    }

    @MainActor
    private func acceptLaunch(_ result: HostActionClient.GuestLaunchResult) {
        switch result {
        case .nativeWindow(let ticket):
            openNativeGuestWindow?(ticket)
        case .classicJIT(let ticket):
            classicJITTicket = ticket
            showsClassicJIT = true
        case .refused(let error):
            launchError = error
            failedSwitch = true
        case .confirmRestart:
            launchError = nil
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
        await refresh(movingDetails: nil)
    }

    private var isRefreshing: Bool { refreshRequest != nil }

    @MainActor
    private func refresh(movingDetails: (app: LCAppID, destination: LCAppID)?,
                         replacesPendingRefresh: Bool = false) async {
        guard replacesPendingRefresh || movingDetails != nil || !isRefreshing else { return }
        let request = UUID()
        refreshRequest = request
        defer {
            if refreshRequest == request { refreshRequest = nil }
        }
        let updated = await repository.refreshAppList()
        if !Task.isCancelled && refreshRequest == request {
            let originalDetails = appDetailsPath.last ?? legacyAppDetails
            let source = originalDetails.map { detailsID(for: $0) }
            let destination = movingDetails.flatMap { $0.app == originalDetails?.id ? $0.destination : nil }
            if updated.host.connection == .connected, scenePhase == .active {
                HostActionClient().markLauncherReady()
            }
            if updated.host.connection != .connected {
                closeProtection()
            } else if let scoped = newlyLockedSettingsApp {
                let current = await HostActionClient().newlyLockedAppSettings(
                    for: scoped, at: scoped.id == source ? destination : nil
                )
                if refreshRequest == request && newlyLockedSettingsApp?.id == scoped.id {
                    newlyLockedSettingsApp = current
                }
            } else if let session = protectionSessionID, protectedApps != nil {
                let current = await HostActionClient().protectedApps(authenticate: false)
                if refreshRequest == request && protectionSessionID == session {
                    if let target = protectionTarget, target == source, let destination {
                        protectionTarget = destination
                    }
                    protectedApps = current.map { apps in
                        guard let protectionTarget else { return apps }
                        return apps.filter { $0.id == protectionTarget && !$0.isHidden }
                    }
                    if current == nil { closeProtection() }
                }
            }
            guard refreshRequest == request else { return }
            if let movingDetails, (appDetailsPath.last ?? legacyAppDetails)?.id == movingDetails.app {
                movedDetails = movingDetails
            }
            snapshot = updated
            reloadSort()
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
