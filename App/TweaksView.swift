import LCManagerKit
import SwiftUI
import UniformTypeIdentifiers

struct TweaksView: View {
    let path: [String]
    let title: String
    @State private var items: [HostTweakItem]?
    @State private var editingItem: HostTweakItem?
    @State private var editingName = ""
    @State private var showsNameEditor = false
    @State private var failed = false
    @State private var deletionFailed = false
    @State private var canDelete = false
    @State private var canImport = false
    @State private var showsImporter = false
    @State private var isImporterOnScreen = false
    @State private var pickedTweaks: [URL] = []
    @State private var importing = false
    @State private var importFailure = ""
    @State private var showsImportFailure = false
    @State private var canSign = false
    @State private var signing = false
    @State private var signingFailure: HostActionClient.TweakSigningResult?
    private let actions = HostActionClient()
    private let importTypes = [
        UTType(filenameExtension: "dylib"),
        UTType(filenameExtension: "framework", conformingTo: .package)
    ].compactMap { $0 }

    var body: some View {
        List {
            Section {
                if let items {
                    ForEach(items) { item in
                        row(item)
                    }
                } else {
                    Text("Tweaks require a compatible primary LiveContainer installation.")
                        .foregroundStyle(.secondary)
                }
            } footer: {
                if items != nil {
                    Text(path.isEmpty
                         ? "This is the global folder. All tweaks put here will be injected to all guest apps. Create a new folder if you use app-specific tweaks."
                         : "This is the app-specific folder. Set the tweak folder and the guest app will pick them up recursively.")
                        .font(.caption)
                        .foregroundStyle(.gray)
                }
            }
        }
        .disabled(signing)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if !signing && canSign {
                    Button(action: sign) {
                        Label("Sign", systemImage: "signature")
                    }
                    .disabled(importing)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if signing {
                    ProgressView()
                        .accessibilityLabel("Signing Tweaks")
                        .accessibilityIdentifier("tweak-signing-progress")
                } else if items != nil {
                    Menu {
                        if canImport {
                            Button {
                                isImporterOnScreen = true
                                showsImporter = true
                            } label: {
                                Label("Import Tweak", systemImage: "square.and.arrow.down")
                            }
                            .disabled(importing)
                        }
                        Button { editName(for: nil) } label: {
                            Label("New folder", systemImage: "folder.badge.plus")
                        }
                    } label: {
                        Label("Add", systemImage: "plus")
                    }
                }
            }
        }
        .task { reload() }
        .refreshable { reload() }
        .sheet(isPresented: $showsImporter, onDismiss: importerDidDismiss) {
            CopiedDocumentPicker(types: importTypes, allowsMultipleSelection: true) { urls in
                pickedTweaks = urls
                showsImporter = false
                if !isImporterOnScreen { importPickedTweaks() }
            }
        }
        .alert("Couldn’t Import Tweak", isPresented: $showsImportFailure) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importFailure)
        }
        .alert("Couldn’t Update Tweaks", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that the item still exists and the new name is available.")
        }
        .alert("Couldn’t Delete Tweak", isPresented: $deletionFailed) {
            Button("OK", role: .cancel) {}
        }
        .alert("Couldn’t Sign Tweaks", isPresented: Binding(
            get: { signingFailure != nil },
            set: { if !$0 { signingFailure = nil } }
        ), presenting: signingFailure) { _ in
            Button("OK", role: .cancel) {}
        } message: { result in
            switch result {
            case .busy:
                Text("LiveContainer is already updating tweaks. Try again when it finishes.")
            case .unavailable:
                Text("A LiveContainer signing certificate is required.")
            default:
                Text("LiveContainer could not sign the libraries in this folder.")
            }
        }
        .background {
            NameEntryAlert(isPresented: $showsNameEditor, name: $editingName,
                           title: editingItem == nil ? String(localized: "Enter the name of new folder")
                                                     : String(localized: "Enter New Name"),
                           fieldIdentifier: "tweak-name", confirm: saveName)
            .allowsHitTesting(false)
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
                Button { editName(for: item) } label: {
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

    private func editName(for item: HostTweakItem?) {
        editingItem = item
        editingName = item?.name ?? ""
        showsNameEditor = true
    }

    private func saveName() {
        let success = editingItem.map { actions.renameTweak($0, to: editingName, in: path) }
            ?? actions.createTweakFolder(named: editingName, in: path)
        reload()
        failed = !success
    }

    private func importerDidDismiss() {
        isImporterOnScreen = false
        importPickedTweaks()
    }

    private func importPickedTweaks() {
        let urls = pickedTweaks
        pickedTweaks = []
        guard !urls.isEmpty else { return }
        let folder = path
        importing = true
        Task {
            let rejected = await Task.detached(priority: .userInitiated) {
                let files = FileManager.default
                let temporary = files.temporaryDirectory.resolvingSymlinksInPath().path
                defer {
                    for url in urls {
                        let copy = url.resolvingSymlinksInPath()
                        if copy.isFileURL && copy.path.hasPrefix(temporary + "/") {
                            try? files.removeItem(at: url)
                        }
                    }
                }
                let host = HostActionClient()
                return urls.first { !host.importTweak(from: $0, in: folder) }
            }.value
            importing = false
            reload()
            if let rejected {
                importFailure = "\(rejected.lastPathComponent) could not be imported. Check that it is a compatible iOS library and its name is available."
                showsImportFailure = true
            }
        }
    }

    private func sign() {
        signing = true
        Task {
            let result = await actions.signTweaks(in: path)
            signing = false
            reload()
            if result != .signed { signingFailure = result }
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
        canImport = items != nil && actions.canImportTweaks
        canSign = items != nil && actions.canSignTweaks
    }
}
