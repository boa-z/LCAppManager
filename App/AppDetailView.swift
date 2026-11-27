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
                if let remark = app.remark {
                    DetailField(label: "Remark", value: remark)
                }
            }
            if app.is32Bit || app.needsJIT {
                Section("Runtime") {
                    if app.is32Bit {
                        DetailField(label: "Architecture", value: "32-bit")
                    }
                    DetailField(label: "Requires JIT", value: app.needsJIT ? "Yes" : "No")
                }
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
