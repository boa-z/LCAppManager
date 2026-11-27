import LCManagerKit
import SwiftUI

struct SourceAppDetailView: View {
    let app: SourceApp
    let repository: AppRepository
    let install: (URL) -> Void
    @State private var installed: [LCManagedApp] = []

    var body: some View {
        List {
            Section("App Information") {
                DetailField(label: "Bundle identifier", value: app.bundleIdentifier)
                if let developer = app.developerName {
                    DetailField(label: "Developer", value: developer)
                }
                if let description = app.localizedDescription, !description.isEmpty {
                    Text(description)
                }
            }
            if !installed.isEmpty {
                Section("Installed Copies") {
                    ForEach(installed) { copy in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(copy.id.scope.rawValue) · \(copy.version)")
                            Text(copy.id.relativeBundleDirectory)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            if let release = SourceUpdateMatcher.newerRelease(for: copy, in: app) {
                                Text("Newer source version: \(release.version)")
                                    .font(.subheadline)
                            }
                        }
                    }
                }
            }
            Section("Versions") {
                if app.versions.isEmpty {
                    Text("No versions available.").foregroundStyle(.secondary)
                }
                ForEach(app.versions.indices, id: \.self) { index in
                    let release = app.versions[index]
                    DisclosureGroup {
                        if let build = release.buildVersion {
                            DetailField(label: "Build", value: build)
                        }
                        if let date = release.date {
                            DetailField(label: "Release date", value: date)
                        }
                        if let size = release.size {
                            DetailField(label: "Download size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        }
                        if let minimum = release.minOSVersion {
                            DetailField(label: "Minimum iOS", value: minimum)
                        }
                        if let maximum = release.maxOSVersion {
                            DetailField(label: "Maximum iOS", value: maximum)
                        }
                        if let notes = release.localizedDescription, !notes.isEmpty {
                            Text(notes)
                        }
                        if #available(iOS 16, *), let url = release.httpsDownloadURL {
                            ShareLink(item: url) {
                                Label("Share Download URL", systemImage: "square.and.arrow.up")
                            }
                        }
                        if let url = release.httpsDownloadURL, HostActionClient().canInstallInPlace {
                            Button { install(url) } label: {
                                Label("Install", systemImage: "arrow.down.circle")
                            }
                        } else if let url = release.httpsDownloadURL, HostActionClient().isAvailable {
                            HostActionButton(label: "Request Install in LiveContainer", systemImage: "arrow.down.circle") {
                                HostActionClient().requestInstall(from: url)
                            }
                        }
                    } label: {
                        Text(release.version)
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .task {
            let snapshot = await repository.refresh()
            if !Task.isCancelled {
                installed = snapshot.apps.filter { $0.bundleIdentifier == app.bundleIdentifier }
            }
        }
    }
}
