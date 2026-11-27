import LCManagerKit
import SwiftUI

struct DataManagementView: View {
    @State private var busy = false
    @State private var review: HostActionClient.UnusedDataReview?
    @State private var error = false
    @State private var outcome: HostActionClient.UnusedDataCleanup?

    var body: some View {
        Form {
            Button("Clean Up Unused Data Folders", role: .destructive, action: prepare)
                .disabled(busy)
            if busy {
                ProgressView()
                    .accessibilityLabel("Processing Data Folders")
            }
        }
        .navigationTitle("Data Management")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Clean Up Unused Data Folders", isPresented: Binding(
            get: { review != nil },
            set: { if !$0 { review = nil } }
        ), presenting: review) { preview in
            if preview.count > 0 {
                Button("Delete", role: .destructive) { clean(preview) }
            }
            Button(preview.count > 0 ? "Cancel" : "OK", role: .cancel) {}
        } message: { preview in
            if preview.count == 0 {
                Text("No unused data folders to clean.")
            } else {
                Text("Delete \(preview.count) unused data folders and their Keychain items?")
            }
        }
        .alert("Couldn’t Verify Unused Data", isPresented: $error) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The Host couldn’t verify the data folders. Review them again before deleting.")
        }
        .alert(outcome?.incomplete == true ? "Cleanup Incomplete" : "Cleanup Complete", isPresented: Binding(
            get: { outcome != nil },
            set: { if !$0 { outcome = nil } }
        ), presenting: outcome) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            if result.incomplete {
                Text("\(result.removed) folders were removed. Some folders or Keychain items could not be cleared.")
            } else {
                Text("\(result.removed) unused data folders were removed.")
            }
        }
    }

    private func prepare() {
        busy = true
        Task {
            let preview = await Task.detached(priority: .userInitiated) {
                HostActionClient().reviewUnusedData()
            }.value
            busy = false
            review = preview
            error = preview == nil
        }
    }

    private func clean(_ preview: HostActionClient.UnusedDataReview) {
        busy = true
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                HostActionClient().cleanUnusedData(preview)
            }.value
            busy = false
            outcome = result
            error = result == nil
        }
    }
}
