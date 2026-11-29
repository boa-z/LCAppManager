import LCManagerKit
import SwiftUI

@main
struct LCAppManagerApp: App {
    private enum Tab {
        case sources, apps, tweaks, settings
    }

    @State private var isDemo: Bool
    @State private var tab = Tab.apps
    @State private var sourceInstallURL: URL?
    @State private var sourceLink: URL?
    @State private var redirectedURL: URL?
    @State private var hostPreferences: [String: Bool]?
    @State private var storeSigningResult: HostActionClient.StoreCertificateResult?
    @State private var artworkRevision = 0
    @Environment(\.scenePhase) private var scenePhase
    private let isSecondaryHost = HostActionClient().isSecondaryHost

    init() {
        _isDemo = State(initialValue: CommandLine.arguments.contains("--demo"))
    }

    var body: some Scene {
        WindowGroup(id: "manager") {
            if #available(iOS 16.1, *), UIApplication.shared.supportsMultipleScenes {
                NativeGuestWindowActions(content: tabs)
            } else {
                tabs
            }
        }
        if #available(iOS 16.1, *), UIApplication.shared.supportsMultipleScenes {
            WindowGroup(id: NativeGuestWindow.sceneID, for: String.self) { $ticket in
                if let ticket {
                    NativeGuestWindow(ticket: ticket)
                }
            }
        }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            let host: any LCHostClient = isDemo ? MockHostClient() : LiveContainerHostClient()
            if !isSecondaryHost {
                SourcesView(repository: AppRepository(host: LiveContainerHostClient()), install: { url in
                    isDemo = false
                    sourceInstallURL = url
                    tab = .apps
                }, isSelected: tab == .sources, sourceLink: $sourceLink)
                .tabItem { Label("Sources", systemImage: "books.vertical") }
                .tag(Tab.sources)
            }

            AppsView(repository: AppRepository(host: host), sourceInstallURL: $sourceInstallURL, redirectedURL: $redirectedURL,
                     strictHiding: hostPreferences?[HostPreference.strictHiding.rawValue], isSelected: tab == .apps,
                     isSecondaryHost: isSecondaryHost) {
                isDemo.toggle()
            }
            .id(isDemo)
            .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }
            .tag(Tab.apps)

            if !isSecondaryHost && HostActionClient().canManageTweaks != false {
                NavigationView {
                    TweaksView(path: [], title: "Tweaks")
                }
                .navigationViewStyle(.stack)
                .tabItem { Label("Tweaks", systemImage: "wrench.and.screwdriver") }
                .tag(Tab.tweaks)
            }

            SettingsView(host: host, isSecondaryHost: isSecondaryHost, values: $hostPreferences,
                         storeSigningResult: $storeSigningResult, switchMode: {
                isDemo.toggle()
            }, artworkDidChange: {
                artworkRevision += 1
            })
            .id(isDemo)
            .tabItem { Label("Settings", systemImage: "gearshape.fill") }
            .tag(Tab.settings)
        }
        .environment(\.hostInterface, HostInterfaceOptions(preferences: hostPreferences, artworkRevision: artworkRevision))
        .onOpenURL { url in
            guard !isDemo else { return }
            if !isSecondaryHost && HostActionClient().matchesSourceLink(url) {
                sourceLink = url
                tab = .sources
                return
            }
            if url.scheme?.lowercased() == "livecontainer",
               let host = url.host?.lowercased(), ["certificate", "manager-signing-result"].contains(host) {
                if let result = HostActionClient().handleSigningStoreCallback(url) {
                    storeSigningResult = result
                    tab = .settings
                }
                return
            }
            redirectedURL = url
            tab = .apps
        }
        .task { reloadHostPreferences() }
        .onChange(of: tab) { selected in
            if selected == .settings { reloadHostPreferences() }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                reloadHostPreferences()
            } else if phase == .background {
                hostPreferences?["canEditStrictHiding"] = false
            }
        }
    }

    private func reloadHostPreferences() {
        hostPreferences = HostActionClient().preferences()
    }
}
