import LCManagerKit
import SwiftUI

struct TweaksView: View {
    let path: [String]
    let title: String
    @State private var items: [HostTweakItem]?
    @State private var nameEditor: TweakNameEdit?
    @State private var failed = false
    @State private var deletionFailed = false
    @State private var canDelete = false
    private let actions = HostActionClient()

    var body: some View {
        List {
            Section {
                if let items {
                    if items.isEmpty {
                        Text("No tweaks in this folder.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(items) { item in
                        row(item)
                    }
                } else {
                    Text("Tweaks require a compatible primary LiveContainer installation.")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                if items != nil {
                    Text(path.isEmpty ? "Global tweaks are available to all apps."
                                      : "This folder can contain app-specific tweaks.")
                }
            }
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if items != nil {
                    Menu {
                        Button { nameEditor = .init(item: nil) } label: {
                            Label("New Folder", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
        }
        .task { reload() }
        .refreshable { reload() }
        .alert("Couldn’t Update Tweaks", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the item still exists and the new name is available.")
        }
        .alert("Couldn’t Delete Tweak", isPresented: $deletionFailed) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $nameEditor) { edit in
            TweakNameView(edit: edit) { name in
                let success: Bool
                if let item = edit.item {
                    success = actions.renameTweak(item, to: name, in: path)
                } else {
                    success = actions.createTweakFolder(named: name, in: path)
                }
                reload()
                return success
            }
        }
    }

    private func row(_ item: HostTweakItem) -> some View {
        HStack {
            if item.kind == .folder {
                NavigationLink {
                    TweaksView(path: path + [item.id], title: item.name)
                } label: {
                    Label(item.name, systemImage: image(for: item.kind))
                        .opacity(item.enabled ? 1 : 0.45)
                }
            } else {
                Label(item.name, systemImage: image(for: item.kind))
                    .opacity(item.enabled ? 1 : 0.45)
                Spacer()
            }
            if item.editable {
                Toggle(item.name, isOn: Binding(
                    get: { items?.first { $0.id == item.id }?.enabled ?? item.enabled },
                    set: { enabled in
                        failed = !actions.setTweak(item, enabled: enabled, in: path)
                        reload()
                    }
                ))
                .labelsHidden()
                .accessibilityIdentifier("tweak-toggle-\(item.id)")
            }
        }
        .contextMenu {
            if item.editable {
                Button { nameEditor = .init(item: item) } label: {
                    Label("Rename", systemImage: "pencil")
                }
                if canDelete {
                    Button(role: .destructive) { delete(item) } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
        .swipeActions {
            if item.editable && canDelete {
                Button(role: .destructive) { delete(item) } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
    }

    private func delete(_ item: HostTweakItem) {
        let folder = path
        Task {
            let success = await Task.detached(priority: .userInitiated) {
                HostActionClient().deleteTweak(item, in: folder)
            }.value
            reload()
            deletionFailed = !success
        }
    }

    private func image(for kind: HostTweakItem.Kind) -> String {
        switch kind {
        case .folder: "folder.fill"
        case .framework: "shippingbox.fill"
        case .library: "building.columns.fill"
        case .file: "document.fill"
        }
    }

    @MainActor private func reload() {
        items = actions.tweaks(in: path)
        canDelete = items != nil && actions.canDeleteTweaks
    }
}
