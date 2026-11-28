import LCManagerKit
import SwiftUI
import UniformTypeIdentifiers

struct AppJITScriptRow: View {
    let app: LCManagedApp
    @Binding var failed: Bool
    @Binding var status: HostActionClient.JITScriptState?
    @State private var showsPicker = false
    @State private var isReading = false
    @State private var fileError: String?

    var body: some View {
        if let status {
            HStack {
                Text("JIT Launch Script")
                Spacer()
                if status.loaded {
                    Text("Script Loaded")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button(action: { save(Data(), expected: status) }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.gray)
                    }
                    .accessibilityLabel("Remove JIT Launch Script")
                    .buttonStyle(.borderless)
                } else {
                    Text("No file selected").foregroundStyle(.gray)
                }
                Button("Select") { showsPicker = true }
                    .accessibilityLabel("Select JIT Launch Script")
                    .buttonStyle(.borderless)
            }
            .disabled(isReading)
            .fileImporter(isPresented: $showsPicker, allowedContentTypes: [.javaScript], onCompletion: selectScript)
            .alert("Error", isPresented: Binding(
                get: { fileError != nil }, set: { if !$0 { fileError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(fileError ?? "")
            }
        }
    }

    private func selectScript(_ result: Result<URL, Error>) {
        guard let status else { return }
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let url = try result.get()
                let script = try await Task.detached(priority: .userInitiated) {
                    guard url.startAccessingSecurityScopedResource() else {
                        throw CocoaError(.fileReadNoPermission)
                    }
                    defer { url.stopAccessingSecurityScopedResource() }
                    let input = try FileHandle(forReadingFrom: url)
                    defer { try? input.close() }
                    return try input.read(upToCount: HostActionClient.maximumJITScriptBytes + 1) ?? Data()
                }.value
                guard !script.isEmpty, script.count <= HostActionClient.maximumJITScriptBytes else {
                    fileError = "Select a nonempty JavaScript file of up to 512 KB."
                    return
                }
                save(script, expected: status)
            } catch CocoaError.userCancelled {
                return
            } catch {
                fileError = error.localizedDescription
            }
        }
    }

    private func save(_ script: Data, expected: HostActionClient.JITScriptState) {
        let host = HostActionClient()
        if let updated = host.saveJITScript(script, expected: expected, for: app) {
            status = updated
        } else {
            status = host.jitScriptState(for: app)
            failed = true
        }
    }
}
