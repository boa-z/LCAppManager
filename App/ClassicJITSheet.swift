import LCManagerKit
import SwiftUI

@available(iOS 16, *)
struct ClassicJITSheet: View {
    let ticket: String
    let close: (Bool) -> Void
    @State private var log = ""
    @State private var started = false

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Please use your favorite way to enable JIT for current LiveContainer.")
                    .padding(.vertical)
                Text(verbatim: log)
                    .font(.system(size: 12).monospaced())
                    .fixedSize(horizontal: false, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(.horizontal)
            .navigationTitle("Waiting for JIT")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { close(false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Run without JIT") { close(true) }
                        .disabled(!started)
                }
            }
            .task {
                if !started {
                    started = HostActionClient().startClassicJIT(ticket) { message in
                        log += message + "\n"
                    }
                    if !started {
                        log = NSLocalizedString("LiveContainer could not prepare the selected app for JIT.", comment: "")
                    }
                }
            }
        }
    }
}
