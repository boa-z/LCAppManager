import LCManagerKit
import SwiftUI

@main
struct LCAppManagerApp: App {
    private enum Tab {
        case sources, apps, tweaks, settings
    }

    @State private var isDemo: Bool
    @State private var tab = Tab.apps

    init() {
        _isDemo = State(initialValue: CommandLine.arguments.contains("--demo"))
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                let host: any LCHostClient = isDemo ? MockHostClient() : LiveContainerHostClient()
                SourcesView(repository: AppRepository(host: LiveContainerHostClient()))
                    .tabItem { Label("Sources", systemImage: "books.vertical") }
                    .tag(Tab.sources)

                AppsView(repository: AppRepository(host: host)) {
                    isDemo.toggle()
                }
                .id(isDemo)
                .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }
                .tag(Tab.apps)

                if HostActionClient().canManageTweaks != false {
                    NavigationView {
                        TweaksView(path: [], title: "Tweaks")
                    }
                    .navigationViewStyle(.stack)
                    .tabItem { Label("Tweaks", systemImage: "wrench.and.screwdriver") }
                    .tag(Tab.tweaks)
                }

                SettingsView(host: host) {
                    isDemo.toggle()
                }
                .id(isDemo)
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
            }
        }
    }
}
