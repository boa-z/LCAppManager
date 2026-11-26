import LCManagerKit
import SwiftUI

struct SourcesView: View {
    @AppStorage("LCAppManager.sourceSubscriptions.v1") private var stored = Data("[]".utf8)
    @State private var showsAddSource = false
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
                        SourceCatalogView(source: source)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.name).font(.headline)
                            Text(source.url.host ?? "")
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
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { showsAddSource = true } label: {
                    Label("Add Source", systemImage: "plus")
                }
                .disabled(subscriptions == nil)
            }
        }
        .sheet(isPresented: $showsAddSource) {
            AddSourceView(save: add)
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
            Text(source.name)
        }
        .alert("Could Not Save Sources", isPresented: $showsSaveError) {}
    }

    private func add(_ source: SourceSubscription) throws {
        var current = try JSONDecoder().decode([SourceSubscription].self, from: stored)
        guard !current.contains(where: { $0.id == source.id }) else {
            throw SourceError.duplicateURL
        }
        current.append(source)
        stored = try JSONEncoder().encode(current)
    }
}
