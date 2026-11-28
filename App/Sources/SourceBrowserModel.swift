import LCManagerKit
import SwiftUI

@MainActor
final class SourceBrowserModel: ObservableObject {
    struct State {
        var catalog: SourceCatalog?
        var error: String?
        fileprivate var request: UUID?
        var isLoading: Bool { request != nil }
    }

    @Published private(set) var states: [URL: State] = [:]
    @Published private(set) var isRefreshingAll = false
    private let cache = SourceCatalogCache()

    func setSubscriptions(_ urls: [URL]) {
        let active = Set(urls)
        for url in states.keys where !active.contains(url) {
            cache.remove(url)
        }
        states = states.filter { active.contains($0.key) }
        for url in urls where states[url] == nil {
            states[url] = State()
        }
    }

    func loadMissing(_ urls: [URL], onLoad: (URL, String) -> Void) async {
        for url in urls where states[url]?.catalog == nil && states[url]?.error == nil {
            await refresh(url, restoreCache: true, onLoad: onLoad)
        }
    }

    func refreshAll(_ urls: [URL], onLoad: (URL, String) -> Void) async {
        guard !isRefreshingAll, !urls.isEmpty else { return }
        isRefreshingAll = true
        defer { isRefreshingAll = false }
        for url in urls {
            await refresh(url, onLoad: onLoad)
        }
    }

    func refresh(_ url: URL, restoreCache: Bool = false, onLoad: (URL, String) -> Void) async {
        guard var state = states[url], !state.isLoading, !Task.isCancelled else { return }
        let request = UUID()
        state.request = request
        state.error = nil
        states[url] = state
        defer {
            if states[url]?.request == request { states[url]?.request = nil }
        }
        if restoreCache {
            let cached = await Task.detached { [cache] in cache.catalog(for: url) }.value
            guard !Task.isCancelled, states[url]?.request == request else { return }
            states[url]?.catalog = cached
        }
        do {
            let (catalog, data, responseURL) = try await SourceClient().fetchResolvedDocument(url)
            guard !Task.isCancelled, states[url]?.request == request else { return }
            cache.store(data, for: url, responseURL: responseURL)
            states[url]?.catalog = catalog
            onLoad(url, catalog.name)
        } catch {
            guard !Task.isCancelled, states[url]?.request == request else { return }
            states[url]?.error = (error as? SourceError)?.localizedDescription ??
                String(localized: "Could not refresh this source. Try again.")
        }
    }
}
