import SwiftUI

struct NewContainerView: View {
    @Binding var name: String
    let create: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            Form {
                TextField("", text: $name)
                    .accessibilityIdentifier("container-name")
            }
            .navigationTitle("Enter the name of new folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        dismiss()
                        create()
                    }
                    .disabled(name.utf16.count > 1024 ||
                              name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
