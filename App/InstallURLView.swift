import LCManagerKit
import SwiftUI

struct InstallURLView: View {
    let didDownload: (URL) -> Void
    private let initialURL: URL?
    @State private var input: String
    @State private var startedInitialDownload = false
    @State private var rejected = false
    @State private var downloadTask: Task<Void, Never>?
    @State private var activeDownloadDirectory: URL?
    @State private var progress: IPAArchiveDownload.Progress?
    @State private var failure: String?
    @Environment(\.dismiss) private var dismiss

    init(initialURL: URL?, didDownload: @escaping (URL) -> Void) {
        self.initialURL = initialURL
        self.didDownload = didDownload
        _input = State(initialValue: initialURL?.absoluteString ?? "")
    }

    var body: some View {
        NavigationView {
            Form {
                Section("Archive or manifest URL") {
                    TextField("https://example.com/app.ipa", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("ipa-url")
                        .disabled(downloadTask != nil)
                }
                if downloadTask != nil {
                    if let progress, progress.expected > 0 {
                        let fraction = min(Double(progress.received) / Double(progress.expected), 1)
                        ProgressView(value: fraction) {
                            Text("Downloading IPA…")
                        } currentValueLabel: {
                            Text(fraction, format: .percent.precision(.fractionLength(0)))
                                .monospacedDigit()
                        }
                    } else {
                        ProgressView("Downloading IPA…")
                    }
                    Button("Cancel Download", role: .cancel) {
                        downloadTask?.cancel()
                        if initialURL != nil { dismiss() }
                    }
                } else if HostActionClient().canInstallInPlace {
                    Button("Download") { beginDownload() }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if let url = try? SourceClient.url(from: input) {
                    HostActionButton(label: "Request Install in LiveContainer", systemImage: "arrow.down.circle") {
                        HostActionClient().requestInstall(from: url)
                    }
                } else {
                    Button("Continue") { rejected = true }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if rejected {
                    Text(failure ?? "Enter a valid HTTPS download URL.").foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Install from URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(downloadTask != nil)
                }
            }
        }
        .navigationViewStyle(.stack)
        .task {
            guard initialURL != nil, !startedInitialDownload, HostActionClient().canInstallInPlace else { return }
            startedInitialDownload = true
            beginDownload()
        }
        .interactiveDismissDisabled(downloadTask != nil)
        .onDisappear { downloadTask?.cancel() }
    }

    @MainActor
    private func beginDownload() {
        rejected = false
        guard let request = try? IPAInstallRequest(input) else {
            failure = IPAInstallError.invalidAddress.localizedDescription
            rejected = true
            return
        }
        progress = nil
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("LCMDownload-\(UUID().uuidString)")
        activeDownloadDirectory = directory
        downloadTask = Task {
            var transferred = false
            defer {
                activeDownloadDirectory = nil
                downloadTask = nil
                if !transferred { try? FileManager.default.removeItem(at: directory) }
            }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                let file = try await IPAArchiveDownload().fetch(request, in: directory) { update in
                    Task { @MainActor in
                        if activeDownloadDirectory == directory { progress = update }
                    }
                }
                try Task.checkCancellation()
                transferred = true
                didDownload(file)
                dismiss()
            } catch {
                if !Task.isCancelled {
                    failure = (error as? IPAInstallError)?.localizedDescription ?? "Could not download the IPA. Try again."
                    rejected = true
                }
            }
        }
    }
}
