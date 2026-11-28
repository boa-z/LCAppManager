import LCManagerKit
import SwiftUI

struct AppStorageDetailView: View {
    let usage: HostStorageReport.AppUsage
    @ScaledMetric(relativeTo: .title) private var iconSize = 58.0

    var body: some View {
        Form {
            Section {
                HStack(spacing: 18) {
                    AppArtworkLoader(app: usage.app) { image, _ in
                        AppArtworkView(image: image, size: iconSize)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(usage.app.remark ?? usage.app.name).font(.headline)
                        Text(usage.app.version).font(.footnote).foregroundStyle(.secondary)
                        Text(usage.app.bundleIdentifier).font(.caption).foregroundStyle(.secondary)
                    }
                }
                storageRow("App Bundle", bytes: usage.bundleBytes)
                storageRow("Containers", bytes: usage.totalBytes - usage.bundleBytes)
            }
            if !usage.app.containers.isEmpty {
                Section("Containers") {
                    ForEach(usage.app.containers) { container in
                        storageRow(Text(container.name), bytes: usage.containerBytes[container.id])
                    }
                }
            }
        }
        .navigationTitle(usage.app.remark ?? usage.app.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func storageRow(_ label: LocalizedStringKey, bytes: Int64?) -> some View {
        storageRow(Text(label), bytes: bytes)
    }

    private func storageRow(_ label: Text, bytes: Int64?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            label
            Spacer(minLength: 8)
            Group {
                if let bytes {
                    Text(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                } else {
                    Text("Unavailable")
                }
            }
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
