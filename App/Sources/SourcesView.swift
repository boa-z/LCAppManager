import LCManagerKit
import SwiftUI

struct SourcesView: View {
    let repository: AppRepository
    let install: (URL) -> Void
    let isSelected: Bool
    @Binding var sourceLink: URL?
    @AppStorage("LCAppManager.sourceSubscriptions.v1") private var stored = Data("[]".utf8)
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var browser = SourceBrowserModel()
    @State private var hostURLs: [URL]?
    @State private var checkedMigration = false
    @State private var query = ""
    @State private var expandedSources: Set<URL> = []
    @State private var showsManagement = false
    @State private var removal: SourceSubscription?
    @State private var showsSaveError = false
    @State private var linkError: String?
    private let host = HostActionClient()

    private var localSubscriptions: [SourceSubscription]? {
        try? JSONDecoder().decode([SourceSubscription].self, from: stored)
    }

    private var subscriptions: [SourceSubscription]? {
        guard host.canManageSourceSubscriptions else { return localSubscriptions }
        return hostURLs?.map { SourceSubscription(url: $0, name: browser.states[$0]?.catalog?.name) }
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
                        Text("Add a source to start browsing apps.")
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
                    .refreshable { await refreshSources() }
                }
            } else {
                Text("Saved sources could not be read.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Sources")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "App, developer, or bundle identifier")
        .task(id: isSelected) {
            guard isSelected else { return }
            syncHostSubscriptions()
            await loadSubscriptions()
        }
        .onChange(of: scenePhase) { phase in
            if isSelected && phase == .active { syncHostSubscriptions() }
        }
        .onChange(of: urls) { _ in
            Task { await loadSubscriptions() }
        }
        .task(id: sourceLink) { openSourceLink() }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if browser.isRefreshingAll {
                    ProgressView()
                } else {
                    Button {
                        Task { await refreshSources() }
                    } label: {
                        Label("Refresh All", systemImage: "arrow.clockwise")
                    }
                    .disabled(urls.isEmpty && !host.canManageSourceSubscriptions)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showsManagement = true } label: {
                    Label("Add Source", systemImage: "plus")
                }
                .disabled(subscriptions == nil)
            }
        }
        .sheet(isPresented: $showsManagement) {
            let management = ManageSourcesView(subscriptions: subscriptions ?? [], browser: browser, add: add, remove: remove) { urls in
                _ = try merge(urls.map { SourceSubscription(url: $0, name: nil) })
            }
            if #available(iOS 16, *) {
                management.presentationDetents([.large])
            } else {
                management
            }
        }
        .confirmationDialog(
            "Remove Source",
            isPresented: Binding(
                get: { removal != nil },
                set: { if !$0 { removal = nil } }
            ),
            presenting: removal
        ) { source in
            Button("Remove", role: .destructive) {
                do { try remove(source) } catch { showsSaveError = true }
            }
            Button("Cancel", role: .cancel) { removal = nil }
        } message: { source in
            Text("Remove \"\(source.displayName)\" from your sources?")
        }
        .alert("Could Not Save Sources", isPresented: $showsSaveError) {}
        .alert("Error", isPresented: Binding(
            get: { linkError != nil }, set: { if !$0 { linkError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(linkError ?? "")
        }
    }

    private func loadSubscriptions() async {
        let current = urls
        browser.setSubscriptions(current)
        expandedSources.formIntersection(Set(current))
        await browser.loadMissing(current, onLoad: updateName)
    }

    private func syncHostSubscriptions() {
        guard host.canManageSourceSubscriptions else { return }
        let migration = checkedMigration ? nil : localSubscriptions?.map(\.url)
        do {
            hostURLs = try host.sourceSubscriptions(migration.map { .migrate($0) } ?? .read).urls
            if migration != nil { checkedMigration = true }
        } catch {
            hostURLs = try? host.sourceSubscriptions(.read).urls
        }
    }

    private func refreshSources() async {
        syncHostSubscriptions()
        let current = urls
        browser.setSubscriptions(current)
        await browser.refreshAll(current, onLoad: updateName)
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

    private func add(_ input: String) throws {
        let url = try SourceClient.subscriptionURL(from: input)
        guard try merge([SourceSubscription(url: url, name: nil)]) else {
            throw SourceError.duplicateURL
        }
    }

    private func remove(_ source: SourceSubscription) throws {
        if host.canManageSourceSubscriptions {
            hostURLs = try host.sourceSubscriptions(.remove(source.url)).urls
            browser.setSubscriptions(urls)
            return
        }
        let current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
        let remaining = current.filter { $0.id != source.id }
        stored = try JSONEncoder().encode(remaining)
        browser.setSubscriptions(remaining.map(\.url))
    }

    private func merge(_ sources: [SourceSubscription]) throws -> Bool {
        if host.canManageSourceSubscriptions {
            if !checkedMigration { syncHostSubscriptions() }
            let result = try host.sourceSubscriptions(.add(sources.map(\.url)))
            hostURLs = result.urls
            return result.changed
        }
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
        guard !host.canManageSourceSubscriptions else { return }
        do {
            var current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
            guard let index = current.firstIndex(where: { $0.url == url }), current[index].name != name else { return }
            current[index] = SourceSubscription(url: url, name: name)
            stored = try JSONEncoder().encode(current)
        } catch {
            showsSaveError = true
        }
    }

    private func openSourceLink() {
        guard let sourceLink else { return }
        self.sourceLink = nil
        let items = URLComponents(url: sourceLink, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let urls = items.filter { $0.name == "url" }
        do {
            guard urls.count == 1, let value = urls.first?.value else { throw SourceError.invalidURL }
            try add(value)
        } catch {
            linkError = error.localizedDescription
        }
    }
}
