import LCManagerKit
import SwiftUI

struct StorageManagementView: View {
    @State private var report: HostStorageReport?
    @State private var failed = false

    var body: some View {
        Form {
            Section("Total Storage") {
                if let report {
                    StorageSummaryView(report: report)
                } else if failed {
                    Text("Couldn’t calculate storage usage.")
                        .foregroundStyle(.secondary)
                    Button("Try Again") { Task { await load() } }
                } else {
                    ProgressView("Calculating Storage…")
                }
            }
            Section("Installed Apps") {
                if let report {
                    if report.apps.isEmpty {
                        Text("No app storage data.").foregroundStyle(.secondary)
                    }
                    ForEach(report.apps) { usage in
                        NavigationLink {
                            AppStorageDetailView(usage: usage)
                        } label: {
                            HStack(spacing: 12) {
                                AppArtworkLoader(app: usage.app) { image, _ in
                                    AppArtworkView(image: image, size: 28)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(usage.app.remark ?? usage.app.name)
                                    if let lastLaunched = usage.app.lastLaunched {
                                        Text("Last Launched \(lastLaunched.formatted(date: .numeric, time: .omitted))")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(ByteCountFormatter.string(fromByteCount: usage.totalBytes, countStyle: .file))
                                    .foregroundStyle(.secondary)
                                    .layoutPriority(1)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Storage Management")
        .navigationBarTitleDisplayMode(.inline)
        .task { if report == nil { await load() } }
        .refreshable { await load() }
    }

    @MainActor
    private func load() async {
        failed = false
        let result = await Task.detached(priority: .utility) { HostActionClient().storageReport() }.value
        guard !Task.isCancelled else { return }
        report = result
        failed = result == nil
    }
}
