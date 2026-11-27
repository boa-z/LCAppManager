import LCManagerKit
import SwiftUI

struct InstallURLView: View {
    @State private var input = ""
    @State private var rejected = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                Section("IPA URL") {
                    TextField("https://example.com/app.ipa", text: $input)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("ipa-url")
                }
                if let url {
                    HostActionButton(label: "Request Install in LiveContainer", systemImage: "arrow.down.circle") {
                        HostActionClient().requestInstall(from: url)
                    }
                } else {
                    Button("Continue") { rejected = true }
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if rejected && url == nil {
                    Text("Enter a valid HTTPS download URL.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Install from URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var url: URL? {
        try? SourceClient.url(from: input)
    }
}
