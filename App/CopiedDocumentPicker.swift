import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct CopiedDocumentPicker: UIViewControllerRepresentable {
    let types: [UTType]
    let allowsMultipleSelection: Bool
    let selectFiles: ([URL]) -> Void

    init(types: [UTType], select: @escaping (URL?) -> Void) {
        self.init(types: types, allowsMultipleSelection: false) { select($0.first) }
    }

    init(types: [UTType], allowsMultipleSelection: Bool, selectFiles: @escaping ([URL]) -> Void) {
        self.types = types
        self.allowsMultipleSelection = allowsMultipleSelection
        self.selectFiles = selectFiles
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(selectFiles: selectFiles)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = allowsMultipleSelection
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let selectFiles: ([URL]) -> Void

        init(selectFiles: @escaping ([URL]) -> Void) {
            self.selectFiles = selectFiles
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            selectFiles(urls)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            selectFiles([])
        }
    }
}
