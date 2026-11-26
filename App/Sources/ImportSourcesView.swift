import LCManagerKit
import SwiftUI

struct ImportSourcesView: View {
    let existingURLs: Set<URL>
    let save: ([URL]) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var preview: SourceURLList?
    @State private var showsFilePicker = false
    @State private var isReading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationView {
            Form {
                if let preview {
                    review(preview)
                } else {
                    Section {
                        TextEditor(text: $text)
                            .frame(minHeight: 140)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel("Source URLs")
                            .accessibilityIdentifier("bulk-source-urls")
                        Button {
                            showsFilePicker = true
                        } label: {
                            Label("Choose Text File", systemImage: "folder")
                        }
                    } header: {
                        Text("One HTTPS URL per line")
                    }
                    .disabled(isReading)

                    if isReading {
                        ProgressView("Reading source list…")
                    }
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Import Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if preview == nil {
                        Button("Cancel") { dismiss() }
                    } else {
                        Button("Edit") {
                            preview = nil
                            errorMessage = nil
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if let preview {
                        Button("Add Sources") { submit(preview) }
                            .disabled(preview.urls.isEmpty)
                    } else {
                        Button("Review") { prepareReview(text) }
                            .disabled(text.isEmpty || isReading)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .fileImporter(isPresented: $showsFilePicker, allowedContentTypes: [.plainText], onCompletion: importFile)
    }

    @ViewBuilder
    private func review(_ preview: SourceURLList) -> some View {
        Section("Ready to Add") {
            if preview.urls.isEmpty {
                Text("No new source URLs.").foregroundStyle(.secondary)
            }
            ForEach(preview.urls, id: \.self) { url in
                Text(url.absoluteString)
            }
        }
        if preview.duplicateCount > 0 || !preview.invalidLines.isEmpty {
            Section("Skipped Lines") {
                if preview.duplicateCount > 0 {
                    Text("Duplicate URLs: \(preview.duplicateCount)")
                }
                if !preview.invalidLines.isEmpty {
                    Text("Invalid URLs: \(preview.invalidLines.count)")
                }
            }
        }
    }

    private func prepareReview(_ input: String) {
        errorMessage = nil
        do {
            preview = try SourceURLList(text: input, excluding: existingURLs)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func submit(_ preview: SourceURLList) {
        do {
            try save(preview.urls)
            dismiss()
        } catch {
            errorMessage = (error as? SourceError)?.localizedDescription
                ?? String(localized: "Could not save the source subscriptions.")
        }
    }

    private func importFile(_ result: Result<URL, any Error>) {
        errorMessage = nil
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let file = try result.get()
                let input = try await Task.detached { try SourceURLList.readText(from: file) }.value
                text = input
                prepareReview(input)
            } catch let error as SourceError {
                errorMessage = error.localizedDescription
            } catch {
                errorMessage = String(localized: "Could not read the source list file.")
            }
        }
    }
}
