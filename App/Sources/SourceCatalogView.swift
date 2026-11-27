import LCManagerKit
import SwiftUI

struct SourceCatalogView: View {
    let source: SourceSubscription
    let repository: AppRepository
    let install: (URL) -> Void
    let updateName: (String) -> Void
    @State private var catalog: SourceCatalog?
    @State private var query = ""
    @State private var isRefreshing = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.secondary)
            }
            if let catalog {
                let apps = catalog.apps(matching: query)
                if apps.isEmpty {
                    Text(catalog.apps.isEmpty ? "This source has no apps." : "No matching apps.")
                        .foregroundStyle(.secondary)
                }
                ForEach(apps) { app in
                    NavigationLink {
                        SourceAppDetailView(app: app, repository: repository, install: install)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.name).font(.headline)
                            Text(app.developerName ?? app.bundleIdentifier)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } else if errorMessage == nil {
                ProgressView("Loading catalog…")
            }
        }
        .navigationTitle(catalog?.name ?? source.displayName)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "App, developer, or bundle identifier")
        .refreshable { await refresh() }
        .task {
            if catalog == nil { await refresh() }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await refresh() }
                } label: {
                    Label("Refresh Source", systemImage: "arrow.clockwise")
                }
                .disabled(isRefreshing)
            }
        }
    }

    @MainActor
    private func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let updated = try await SourceClient().fetch(source.url)
            try Task.checkCancellation()
            catalog = updated
            updateName(updated.name)
            errorMessage = nil
        } catch let error as SourceError {
            errorMessage = error.localizedDescription
        } catch {
            if !Task.isCancelled {
                errorMessage = String(localized: "Could not refresh this source. Try again.")
            }
        }
    }
}
