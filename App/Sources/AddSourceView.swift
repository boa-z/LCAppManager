import LCManagerKit
import SwiftUI

struct AddSourceView: View {
    let save: (SourceSubscription, SourceCatalog) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var pendingURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            Form {
                Section("Source URL") {
                    TextField("https://example.com/source.json", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .disabled(pendingURL != nil)
                        .accessibilityIdentifier("source-url")
                }
                if pendingURL != nil {
                    ProgressView("Checking source…")
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("source-add-error")
                }
            }
            .navigationTitle("Add Source")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: submit)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingURL != nil)
                }
            }
        }
        .navigationViewStyle(.stack)
        .task(id: pendingURL) {
            guard let url = pendingURL else { return }
            defer { pendingURL = nil }
            do {
                let catalog = try await SourceClient().fetch(url)
                try Task.checkCancellation()
                try save(SourceSubscription(url: url, name: catalog.name), catalog)
                dismiss()
            } catch let error as SourceError {
                errorMessage = error.localizedDescription
            } catch {
                if !Task.isCancelled {
                    errorMessage = String(localized: "Could not add the source. Check the URL and try again.")
                }
            }
        }
    }

    private func submit() {
        errorMessage = nil
        do {
            pendingURL = try SourceClient.url(from: input)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
