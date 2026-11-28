import LCManagerKit
import SwiftUI

struct SourceCatalogView: View {
    let source: SourceSubscription
    let state: SourceBrowserModel.State?
    let apps: [SourceApp]
    let isFiltering: Bool
    let isExpanded: Bool
    let repository: AppRepository
    let install: (URL) -> Void
    let toggleExpansion: () -> Void
    let refresh: () -> Void
    let remove: () -> Void

    private var title: String { state?.catalog?.name ?? source.displayName }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Button(action: toggleExpansion) {
                    HStack(spacing: 10) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .foregroundStyle(.secondary)
                        SourceArtwork(url: state?.catalog?.primaryIconURL,
                                      size: 36, cornerRadius: 8)
                        Text(title).font(.title2.bold())
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("source-\(source.url.absoluteString)")
                .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
                .contextMenu { actions }
                Spacer()
                if state?.isLoading == true {
                    ProgressView()
                } else {
                    Menu {
                        actions
                    } label: {
                        Label("Source Actions", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                            .imageScale(.large)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let subtitle = state?.catalog?.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.footnote).foregroundStyle(.secondary)
            }
            if let error = state?.error {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Unable to refresh this source.").font(.subheadline.bold())
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Refresh", action: refresh).font(.footnote)
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
            }
            if (isExpanded || isFiltering), state?.catalog != nil {
                LazyVStack(spacing: 12) {
                    ForEach(apps.prefix(50)) { app in
                        SourceAppCard(app: app, sourceURL: source.url, sourceTint: state?.catalog?.tintColor,
                                      repository: repository, install: install)
                    }
                    if apps.isEmpty && !isFiltering {
                        Text("No apps available in this source.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if apps.count > 50 {
                        Text("There are too many apps in current repository, please use search instead.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else if state?.catalog == nil, state?.error == nil {
                Text(source.url.host ?? source.url.absoluteString)
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityHidden(source.displayName == source.url.host)
                if state?.isLoading == true {
                    ProgressView("Loading...")
                }
            }
        }
    }

    @ViewBuilder
    private var actions: some View {
        Button(action: refresh) {
            Label("Refresh", systemImage: "arrow.clockwise")
        }
        .disabled(state?.isLoading == true)
        Button(role: .destructive, action: remove) {
            Label("Remove Source", systemImage: "trash")
        }
    }
}
