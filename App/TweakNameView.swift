import LCManagerKit
import SwiftUI

struct TweakNameEdit: Identifiable {
    let item: HostTweakItem?
    var id: String { item.map { "rename-\($0.id)" } ?? "create" }
}

struct TweakNameView: View {
    let save: (String) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var failed = false
    private let title: LocalizedStringKey

    init(edit: TweakNameEdit, save: @escaping (String) -> Bool) {
        self.save = save
        _name = State(initialValue: edit.item?.name ?? "")
        title = edit.item == nil ? "New Folder" : "Rename"
    }

    var body: some View {
        NavigationView {
            Form {
                TextField("Name", text: $name)
                    .autocorrectionDisabled()
                if failed {
                    Text("Couldn’t save this name. Check for an invalid name or an existing item.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if save(cleanName) {
                            dismiss()
                        } else {
                            failed = true
                        }
                    }
                    .disabled(cleanName.isEmpty)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var cleanName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
