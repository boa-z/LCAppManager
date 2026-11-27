import LCManagerKit
import SwiftUI

struct ProtectedAppsView: View {
    let reload: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openNativeGuestWindow) private var openNativeGuestWindow
    @State private var apps: [LCManagedApp]?
    @State private var isLoading = true
    @State private var failed = false
    @State private var launchFailed = false
    @State private var launchError: String?
    private let actions = HostActionClient()

    var body: some View {
        NavigationView {
            List {
                if let apps {
                    if apps.isEmpty {
                        Text("No hidden or locked apps.")
                    } else {
                        section("Hidden Apps", apps: apps.filter(\.isHidden))
                        section("Locked Apps", apps: apps.filter { !$0.isHidden })
                    }
                } else if isLoading {
                    ProgressView()
                } else {
                    Button("Authenticate") {
                        Task { await load() }
                    }
                }
            }
            .navigationTitle("Protected Apps")
            .navigationBarTitleDisplayMode(.inline)
            .disabled(isLoading)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Couldn’t Update Protection", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
            .alert("Couldn’t Open App", isPresented: $launchFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(launchError ?? "The app or its data container is no longer available in this session.")
            }
        }
        .navigationViewStyle(.stack)
        .privacySensitive()
        .task { await load() }
        .onChange(of: scenePhase) { phase in
            if phase == .background {
                apps = nil
                dismiss()
            }
        }
        .onDisappear {
            apps = nil
            Task { await actions.closeProtectionSession() }
        }
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, apps: [LCManagedApp]) -> some View {
        if !apps.isEmpty {
            Section(title) {
                ForEach(AppSortOrder.alphabetical.sort(apps)) { app in
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 0) {
                            if actions.canLaunchProtectedApps {
                                launchControls(for: app)
                            }
                            if actions.canEditProtectedLaunchPreferences {
                                NavigationLink("Launch Settings") {
                                    AppLaunchSettingsView(app: app, canEdit: true)
                                }
                            }
                            if app.isHidden {
                                Button("Unhide App") { change(.unhide, app: app) }
                            } else {
                                Button("Hide App") { change(.hide, app: app) }
                            }
                            Button("Unlock App") { change(.unlock, app: app) }
                        }
                        .buttonStyle(.borderless)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(app.name).foregroundStyle(.primary)
                            Text(app.id.scope.rawValue).font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityIdentifier("protected-app-\(app.id.scope.rawValue)-\(app.id.relativeBundleDirectory)")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func launchControls(for app: LCManagedApp) -> some View {
        Button("Run") {
            launch(app, container: app.containers.first { $0.id == app.defaultContainerID })
        }
        if app.containers.count > 1 {
            Menu("Run in Data Container") {
                ForEach(app.containers) { container in
                    Button(container.name) { launch(app, container: container) }
                }
            }
        }
    }

    @MainActor
    private func launch(_ app: LCManagedApp, container: LCAppContainer?) {
        isLoading = true
        Task {
            defer { isLoading = false }
            switch await actions.launchGuest(app, container: container,
                                             supportsNativeWindows: openNativeGuestWindow != nil) {
            case .opened:
                break
            case .nativeWindow(let ticket):
                openNativeGuestWindow?(ticket)
            case .refused(let error):
                launchError = error
                launchFailed = true
            }
        }
    }

    @MainActor
    private func load() async {
        isLoading = true
        let result = await actions.protectedApps()
        if !Task.isCancelled && scenePhase != .background {
            apps = result
        }
        isLoading = false
    }

    private func change(_ action: HostProtectionAction, app: LCManagedApp) {
        isLoading = true
        Task {
            failed = !(await actions.updateProtection(action, for: app))
            await load()
            await reload()
        }
    }
}
