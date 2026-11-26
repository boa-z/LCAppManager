import SwiftUI

struct HostActionButton: View {
    let label: LocalizedStringKey
    let systemImage: String
    let request: () -> Bool
    @State private var isAlertPresented = false
    @State private var queued = false

    var body: some View {
        Button {
            queued = request()
            isAlertPresented = true
        } label: {
            Label(label, systemImage: systemImage)
        }
        .alert(queued ? "Request Queued" : "Request Unavailable", isPresented: $isAlertPresented) {
            Button("OK", role: .cancel) {}
        } message: {
            if queued {
                Text("Exit the Guest and reopen LiveContainer within 10 minutes to review this request.")
            } else {
                Text("LiveContainer could not accept this request. Check for a pending request in the host.")
            }
        }
    }
}
