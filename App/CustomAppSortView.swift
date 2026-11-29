import LCManagerKit
import SwiftUI

struct CustomAppSortView: View {
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var nameSize = 16.0
    @ScaledMetric(relativeTo: .caption) private var versionSize = 12.0
    @ScaledMetric(relativeTo: .caption2) private var containerSize = 10.0
    @State private var apps: [LCManagedApp]
    @State private var hiddenApps: [LCManagedApp]
    let save: ([LCManagedApp]) -> Void

    init(apps: [LCManagedApp], hiddenApps: [LCManagedApp], save: @escaping ([LCManagedApp]) -> Void) {
        _apps = State(initialValue: apps)
        _hiddenApps = State(initialValue: hiddenApps)
        self.save = save
    }

    var body: some View {
        NavigationView {
            Form {
                ForEach(apps, content: row)
                    .onMove { apps.move(fromOffsets: $0, toOffset: $1) }
                if !hiddenApps.isEmpty {
                    Section("Hidden Apps") {
                        ForEach(hiddenApps, content: row)
                            .onMove { hiddenApps.move(fromOffsets: $0, toOffset: $1) }
                    }
                }
                Section {
                    Button("Reset") {
                        apps = AppSortOrder.alphabetical.sort(apps)
                        hiddenApps = AppSortOrder.alphabetical.sort(hiddenApps)
                    }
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
                        save(apps + hiddenApps)
                        dismiss()
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ app: LCManagedApp) -> some View {
        HStack {
            AppArtworkLoader(app: app) { image, _ in
                AppArtworkView(image: image)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                    .font(.system(size: nameSize, weight: .bold))
                Text("\(app.version) - \(app.bundleIdentifier)")
                    .font(.system(size: versionSize))
                    .foregroundStyle(.secondary)
                Text(app.containers.first { $0.id == app.defaultContainerID }?.name ?? String(localized: "No Data Folder"))
                    .font(.system(size: containerSize))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer()
        }
        .padding(.vertical, 4)
        .privacySensitive(app.isHidden)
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
