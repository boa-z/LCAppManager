import LCManagerKit
import SwiftUI

struct SourcesView: View {
    let repository: AppRepository
    let install: (URL) -> Void
    @AppStorage("LCAppManager.sourceSubscriptions.v1") private var stored = Data("[]".utf8)
    @State private var showsAddSource = false
    @State private var showsImport = false
    @State private var showsExporter = false
    @State private var exportDocument: SourceListDocument?
    @State private var removal: SourceSubscription?
    @State private var showsSaveError = false

    var body: some View {
        if #available(iOS 16, *) {
            NavigationStack { screen }
        } else {
            NavigationView { screen }
                .navigationViewStyle(.stack)
        }
    }

    private var screen: some View {
        let subscriptions = try? JSONDecoder().decode([SourceSubscription].self, from: stored)
        return List {
            if let subscriptions {
                if subscriptions.isEmpty {
                    Text("Add an AltStore-compatible source to browse its apps.")
                        .foregroundStyle(.secondary)
                }
                ForEach(subscriptions) { source in
                    NavigationLink {
                        SourceCatalogView(source: source, repository: repository, install: install) { name in
                            updateName(name, for: source.url)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.displayName).font(.headline)
                            Text((source.url.host ?? "") + source.url.path)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions(allowsFullSwipe: false) {
                        Button(role: .destructive) { removal = source } label: {
                            Label("Remove", systemImage: "trash")
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) { removal = source } label: {
                            Label("Remove Source", systemImage: "trash")
                        }
                    }
                }
            } else {
                Text("Saved sources could not be read.")
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Sources")
        .toolbar {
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

    private func add(_ source: SourceSubscription) throws {
        guard try merge([source]) else {
            throw SourceError.duplicateURL
        }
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

    private func updateName(_ name: String, for url: URL) {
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
