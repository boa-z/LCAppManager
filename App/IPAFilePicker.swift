import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct IPAFilePicker: UIViewControllerRepresentable {
    let select: (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(select: select)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let types = ["ipa", "tipa"].compactMap { UTType(filenameExtension: $0) }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        private let select: (URL?) -> Void

        init(select: @escaping (URL?) -> Void) {
            self.select = select
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            select(urls.first)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            select(nil)
        }
    }
}
