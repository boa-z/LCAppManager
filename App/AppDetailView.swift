import LCManagerKit
import SwiftUI

struct AppDetailView: View {
    let app: LCManagedApp
    let isDemo: Bool

    var body: some View {
        List {
            Section(isDemo ? "Sample app details" : "App details") {
                DetailField(label: "Bundle identifier", value: app.bundleIdentifier)
                DetailField(label: "Version", value: app.version)
                DetailField(label: "Storage", value: app.id.scope.rawValue)
                DetailField(label: "Bundle directory", value: app.id.relativeBundleDirectory)
            }
            if !isDemo && HostActionClient().isAvailable {
                Section("Actions") {
                    HostActionButton(label: "Request Launch in LiveContainer", systemImage: "play.circle") {
                        HostActionClient().requestLaunch(of: app)
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
