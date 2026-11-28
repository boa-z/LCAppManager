import LCManagerKit
import SwiftUI

struct SourcesView: View {
    let repository: AppRepository
    let install: (URL) -> Void
    @AppStorage("LCAppManager.sourceSubscriptions.v1") private var stored = Data("[]".utf8)
    @StateObject private var browser = SourceBrowserModel()
    @State private var query = ""
    @State private var expandedSources: Set<URL> = []
    @State private var showsAddSource = false
    @State private var showsImport = false
    @State private var showsExporter = false
    @State private var exportDocument: SourceListDocument?
    @State private var removal: SourceSubscription?
    @State private var showsSaveError = false

    private var subscriptions: [SourceSubscription]? {
        try? JSONDecoder().decode([SourceSubscription].self, from: stored)
    }

    private var urls: [URL] { (subscriptions ?? []).map(\.url) }

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { screen }
        } else {
            NavigationView { screen }
                .navigationViewStyle(.stack)
        }
    }

    private var screen: some View {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return Group {
            if let subscriptions {
                if subscriptions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "link.badge.plus").font(.system(size: 48))
                            .accessibilityHidden(true)
                        Text("Add an AltStore-compatible source to browse its apps.")
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(.secondary)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    let matches = Dictionary(subscriptions.map { source in
                        (source.url, browser.states[source.url]?.catalog?.apps(matching: search) ?? [])
                    }, uniquingKeysWith: { first, _ in first })
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(subscriptions) { source in
                                SourceCatalogView(source: source, state: browser.states[source.url], apps: matches[source.url] ?? [],
                                                  isFiltering: !search.isEmpty, isExpanded: expandedSources.contains(source.url),
                                                  repository: repository, install: install,
                                                  toggleExpansion: { toggleExpansion(for: source.url) },
                                                  refresh: { Task { await browser.refresh(source.url, onLoad: updateName) } },
                                                  remove: { removal = source })
                            }
                            if !search.isEmpty, matches.values.allSatisfy(\.isEmpty), urls.allSatisfy(isSettled) {
                                Text("No matching apps.").foregroundStyle(.secondary).padding()
                            }
                        }
                        .padding()
                    }
                    .refreshable { await browser.refreshAll(urls, onLoad: updateName) }
                }
            } else {
                Text("Saved sources could not be read.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Sources")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "App, developer, or bundle identifier")
        .task { await loadSubscriptions() }
        .onChange(of: urls) { _ in
            Task { await loadSubscriptions() }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if browser.isRefreshingAll {
                    ProgressView()
                } else {
                    Button {
                        Task { await browser.refreshAll(urls, onLoad: updateName) }
                    } label: {
                        Label("Refresh All Sources", systemImage: "arrow.clockwise")
                    }
                    .disabled(urls.isEmpty)
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Menu {
                    Button { showsImport = true } label: {
                        Label("Import Sources", systemImage: "square.and.arrow.down")
                    }
                    Button { exportSources() } label: {
                        Label("Export Sources", systemImage: "square.and.arrow.up")
                    }
                    .disabled(subscriptions?.isEmpty != false)
                } label: {
                    Label("Manage Sources", systemImage: "ellipsis.circle")
                }
                .disabled(subscriptions == nil)
                Button { showsAddSource = true } label: {
                    Label("Add Source", systemImage: "plus")
                }
                .disabled(subscriptions == nil)
            }
        }
        .sheet(isPresented: $showsAddSource) {
            AddSourceView(save: add)
        }
        .sheet(isPresented: $showsImport) {
            ImportSourcesView(existingURLs: Set((subscriptions ?? []).map(\.url))) { urls in
                _ = try merge(urls.map { SourceSubscription(url: $0, name: nil) })
            }
        }
        .fileExporter(
            isPresented: $showsExporter,
            document: exportDocument,
            contentType: .plainText,
            defaultFilename: "LCAppManager-Sources.txt"
        ) { result in
            exportDocument = nil
            if case .failure = result { showsSaveError = true }
        }
        .confirmationDialog(
            "Remove Source?",
            isPresented: Binding(
                get: { removal != nil },
                set: { if !$0 { removal = nil } }
            ),
            titleVisibility: .visible,
            presenting: removal
        ) { source in
            Button("Remove Source", role: .destructive) {
                do {
                    let current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
                    stored = try JSONEncoder().encode(current.filter { $0.id != source.id })
                } catch {
                    showsSaveError = true
                }
            }
        } message: { source in
            Text(source.displayName)
        }
        .alert("Could Not Save Sources", isPresented: $showsSaveError) {}
    }

    private func loadSubscriptions() async {
        let current = urls
        browser.setSubscriptions(current)
        expandedSources.formIntersection(Set(current))
        await browser.loadMissing(current, onLoad: updateName)
    }

    private func isSettled(_ url: URL) -> Bool {
        guard let state = browser.states[url], !state.isLoading else { return false }
        return state.catalog != nil || state.error != nil
    }

    private func toggleExpansion(for url: URL) {
        withAnimation(.easeInOut) {
            if !expandedSources.insert(url).inserted { expandedSources.remove(url) }
        }
    }

    private func add(_ source: SourceSubscription, catalog: SourceCatalog) throws {
        guard try merge([source]) else {
            throw SourceError.duplicateURL
        }
        browser.remember(catalog, for: source.url)
    }

    private func merge(_ sources: [SourceSubscription]) throws -> Bool {
        let current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
        var seen = Set(current.map(\.url))
        let additions = sources.filter { seen.insert($0.url).inserted }
        guard !additions.isEmpty else { return false }
        let merged = current + additions
        _ = try SourceURLList.encode(merged.map(\.url))
        stored = try JSONEncoder().encode(merged)
        return true
    }

    private func updateName(_ url: URL, _ name: String) {
        do {
            var current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
            guard let index = current.firstIndex(where: { $0.url == url }), current[index].name != name else { return }
            current[index] = SourceSubscription(url: url, name: name)
            stored = try JSONEncoder().encode(current)
        } catch {
            showsSaveError = true
        }
    }

    private func exportSources() {
        do {
            let current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
            exportDocument = SourceListDocument(data: try SourceURLList.encode(current.map(\.url)))
            showsExporter = true
        } catch {
            showsSaveError = true
        }
    }
}
