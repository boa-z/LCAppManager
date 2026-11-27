import LCManagerKit
import SwiftUI

struct CustomAppSortView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [LCManagedApp]
    let save: ([LCManagedApp]) -> Void

    init(apps: [LCManagedApp], save: @escaping ([LCManagedApp]) -> Void) {
        _apps = State(initialValue: apps)
        self.save = save
    }

    var body: some View {
        NavigationView {
            Form {
                ForEach(apps) { app in
                    HStack {
                        AppArtworkLoader(app: app) { image, _ in
                            AppArtworkView(image: image)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name)
                                .font(.headline)
                            Text("\(app.version) · \(app.bundleIdentifier)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(app.containers.first { $0.id == app.defaultContainerID }?.name ?? "No Data Folder")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                    }
                }
                .onMove { apps.move(fromOffsets: $0, toOffset: $1) }
                Section {
                    Button("Reset") { apps = AppSortOrder.alphabetical.sort(apps) }
                        .foregroundStyle(.orange)
                } footer: {
                    Text("Reset restores alphabetical order. Tap Done to save.")
                }
            }
            .navigationTitle("Custom")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        save(apps)
                        dismiss()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
        }
        .navigationViewStyle(.stack)
    }
}

extension AppSortOrder {
    var title: LocalizedStringKey {
        switch self {
        case .defaultOrder: "Default"
        case .alphabetical: "Name (A–Z)"
        case .reverseAlphabetical: "Name (Z–A)"
        case .lastLaunched: "Last Opened"
        case .installationDate: "Installation Date"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .defaultOrder: "ellipsis"
        case .alphabetical: "chevron.down"
        case .reverseAlphabetical: "chevron.up"
        case .lastLaunched: "clock"
        case .installationDate:
            if #available(iOS 18, *) { "square.and.arrow.down.badge.clock" } else { "square.and.arrow.down" }
        case .custom: "list.bullet"
        }
    }
}
