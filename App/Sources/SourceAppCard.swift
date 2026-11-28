import LCManagerKit
import SwiftUI

struct SourceAppCard: View {
    let app: SourceApp
    let sourceURL: URL
    let sourceTint: String?
    let repository: AppRepository
    let install: (URL) -> Void
    @Environment(\.hostInterface) private var options

    var body: some View {
        let host = HostActionClient()
        HStack(spacing: 12) {
            NavigationLink {
                SourceAppDetailView(app: app, repository: repository, install: install)
            } label: {
                HStack(spacing: 12) {
                    SourceArtwork(url: app.iconURL, size: 60, cornerRadius: 12)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(app.name).font(.headline)
                            if app.isBeta {
                                Text("BETA")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(.orange, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                        Text(versionLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        if let subtitle = app.subtitle ?? app.developerName, !subtitle.isEmpty {
                            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("source-app-\(sourceURL.absoluteString)-\(app.bundleIdentifier)")

            if let url = app.installableRelease?.httpsDownloadURL {
                if host.canInstallInPlace {
                    Button("Install") { install(url) }
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .accessibilityLabel("Install \(app.name)")
                } else if host.isAvailable {
                    HostActionButton(label: "Install", systemImage: "arrow.down.circle") {
                        host.requestInstall(from: url)
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .accessibilityLabel("Install \(app.name)")
                }
            }
        }
        .padding(14)
        .tint(cardTint ?? .accentColor)
        .background(cardTint?.opacity(0.38) ?? Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: 22))
    }

    private var versionLabel: String {
        guard let release = app.installableRelease ?? app.versions.first else { return app.bundleIdentifier }
        if let build = release.buildVersion, !build.isEmpty {
            return "\(release.version) (\(build)) • \(app.bundleIdentifier)"
        }
        return "\(release.version) • \(app.bundleIdentifier)"
    }

    private var cardTint: Color? {
        guard options.dynamicColors, let value = app.tintColor ?? sourceTint else { return nil }
        let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
        guard hex.utf8.count == 6, let rgb = UInt32(hex, radix: 16) else { return nil }
        return Color(red: Double((rgb >> 16) & 255) / 255,
                     green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}
