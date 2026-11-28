import LCManagerKit
import SwiftUI

struct ManageSourcesView: View {
    let subscriptions: [SourceSubscription]
    @ObservedObject var browser: SourceBrowserModel
    let add: (String) throws -> Void
    let remove: (SourceSubscription) throws -> Void
    let importSources: ([URL]) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isURLFocused: Bool
    @State private var input = ""
    @State private var addError: String?
    @State private var showsSaveError = false
    @State private var removal: SourceSubscription?
    @State private var showsImport = false
    @State private var showsExporter = false
    @State private var exportDocument: SourceListDocument?

    var body: some View {
        NavigationView {
            List {
                Section("Current Sources") {
                    if subscriptions.isEmpty {
                        Text("Add a source to start browsing apps.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(subscriptions) { source in
                        let catalog = browser.states[source.url]?.catalog
                        HStack(alignment: .top, spacing: 12) {
                            SourceArtwork(url: catalog?.primaryIconURL, size: 36, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(catalog?.name ?? source.displayName).bold()
                                Text(source.url.absoluteString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        .accessibilityIdentifier("manage-source-\(source.url.absoluteString)")
                        .swipeActions(allowsFullSwipe: false) {
                            Button(role: .destructive) { removal = source } label: {
                                Label("Remove Source", systemImage: "trash")
                            }
                        }
                    }
                }
                Section("Add Manually") {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("https://example.com/source.json", text: $input)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .focused($isURLFocused)
                            .accessibilityIdentifier("source-url")
                            .onSubmit(submit)
                        Button(action: submit) {
                            Text("Add Source").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("submit-source")
                        if let addError {
                            Text(addError)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("source-add-error")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Add Source")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button { showsImport = true } label: {
                            Label("Import Sources", systemImage: "square.and.arrow.down")
                        }
                        Button(action: exportSources) {
                            Label("Export Sources", systemImage: "square.and.arrow.up")
                        }
                        .disabled(subscriptions.isEmpty)
                    } label: {
                        Label("Transfer Sources", systemImage: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog("Remove Source", isPresented: Binding(
                get: { removal != nil }, set: { if !$0 { removal = nil } }
            ), presenting: removal) { source in
                Button("Remove", role: .destructive) {
                    do { try remove(source) } catch { showsSaveError = true }
                }
                Button("Cancel", role: .cancel) { removal = nil }
            } message: { source in
                Text("Remove \"\(source.displayName)\" from your sources?")
            }
            .sheet(isPresented: $showsImport) {
                ImportSourcesView(existingURLs: Set(subscriptions.map(\.url)), save: importSources)
            }
            .fileExporter(isPresented: $showsExporter, document: exportDocument, contentType: .plainText,
                          defaultFilename: "LCAppManager-Sources.txt") { result in
                exportDocument = nil
                if case .failure = result { showsSaveError = true }
            }
            .alert("Could Not Save Sources", isPresented: $showsSaveError) {}
        }
        .navigationViewStyle(.stack)
    }

    private func submit() {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try add(input)
            input = ""
            addError = nil
            isURLFocused = false
        } catch {
            addError = error.localizedDescription
        }
    }

    private func exportSources() {
        do {
            exportDocument = SourceListDocument(data: try SourceURLList.encode(subscriptions.map(\.url)))
            showsExporter = true
        } catch {
            showsSaveError = true
        }
    }
}
