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
                        AppArtworkView(app: app)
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
                    Text("Reset arranges apps alphabetically. Tap Done to save the order.")
                }
            }
            .navigationTitle("Custom Sort")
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
        case .alphabetical: "Alphabetical"
        case .reverseAlphabetical: "Reverse Alphabetical"
        case .lastLaunched: "Last Launched"
        case .installationDate: "Installation Date"
        case .custom: "Custom Sort"
        }
    }

    var systemImage: String {
        switch self {
        case .defaultOrder: "ellipsis"
        case .alphabetical: "chevron.down"
        case .reverseAlphabetical: "chevron.up"
        case .lastLaunched: "clock"
        case .installationDate: "square.and.arrow.down"
        case .custom: "list.bullet"
        }
    }
}
