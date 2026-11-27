import LCManagerKit
import SwiftUI

@main
struct LCAppManagerApp: App {
    private enum Tab {
        case sources, apps, settings
    }

    @State private var isDemo: Bool
    @State private var tab = Tab.apps
    @State private var settingsHost: HostInfo?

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

                Group {
                    if let settingsHost {
                        HostStatusView(host: settingsHost, inSettingsTab: true) {
                            isDemo.toggle()
                        }
                    } else {
                        ProgressView()
                    }
                }
                .task(id: isDemo) { settingsHost = await host.hostInfo() }
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
            }
        }
    }
}
