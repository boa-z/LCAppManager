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
            if !app.containers.isEmpty {
                Section("Containers") {
                    ForEach(app.containers) { container in
                        if container.id == app.defaultContainerID {
                            Label(container.name, systemImage: "checkmark.circle")
                                .accessibilityValue("Default")
                        } else {
                            Text(container.name)
                        }
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}
