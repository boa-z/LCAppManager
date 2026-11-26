import LCManagerKit
import SwiftUI

@main
struct LCAppManagerApp: App {
    private let repository: AppRepository

    init() {
        let demo = CommandLine.arguments.contains("--demo")
        repository = AppRepository(host: demo ? MockHostClient() : LiveContainerHostClient())
    }

    var body: some Scene {
        WindowGroup {
            AppsView(repository: repository)
        }
    }
}
