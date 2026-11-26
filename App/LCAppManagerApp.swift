import LCManagerKit
import SwiftUI

@main
struct LCAppManagerApp: App {
    @State private var isDemo: Bool

    init() {
        _isDemo = State(initialValue: CommandLine.arguments.contains("--demo"))
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                let host: any LCHostClient = isDemo ? MockHostClient() : LiveContainerHostClient()
                AppsView(repository: AppRepository(host: host)) {
                    isDemo.toggle()
                }
                .id(isDemo)
                .tabItem { Label("Apps", systemImage: "square.grid.2x2") }

                SourcesView(repository: AppRepository(host: LiveContainerHostClient()))
                    .tabItem { Label("Sources", systemImage: "tray.full") }
            }
        }
    }
}
