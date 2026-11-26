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
            let host: any LCHostClient = isDemo ? MockHostClient() : LiveContainerHostClient()
            AppsView(repository: AppRepository(host: host)) {
                isDemo.toggle()
            }
            .id(isDemo)
        }
    }
}
