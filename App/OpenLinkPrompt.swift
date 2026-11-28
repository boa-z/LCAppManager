import SwiftUI

struct OpenLinkPrompt: ViewModifier {
    @Binding var isPresented: Bool
    let submit: (String) -> Void
    @State private var address = ""

    private var addressField: some View {
        TextField("scheme://", text: $address)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .keyboardType(.URL)
            .accessibilityIdentifier("open-link-address")
    }

    func body(content: Content) -> some View {
        if #available(iOS 16, *) {
            content.alert("Enter URL or URL Scheme", isPresented: $isPresented) {
                addressField
                Button("OK", action: open)
                Button("Cancel", role: .cancel) { address = "" }
            }
        } else {
            content.sheet(isPresented: $isPresented, onDismiss: { address = "" }) {
                NavigationView {
                    Form { addressField }
                        .navigationTitle("Enter URL or URL Scheme")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { isPresented = false }
                            }
                            ToolbarItem(placement: .confirmationAction) {
                                Button("OK", action: open)
                            }
                        }
                }
                .navigationViewStyle(.stack)
            }
        }
    }

    private func open() {
        let input = address
        address = ""
        isPresented = false
        submit(input)
    }
}
