import SwiftUI
import UIKit

struct NewContainerView: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    @Binding var name: String
    let create: () -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {
        guard isPresented, let presenter = controller.viewIfLoaded?.window?.rootViewController else { return }
        var visible = presenter
        while let presented = visible.presentedViewController {
            guard !(presented is UIAlertController), !presented.isBeingDismissed else { return }
            visible = presented
        }

        let alert = UIAlertController(title: String(localized: "Enter the name of new folder"),
                                      message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = name
            field.clearButtonMode = .always
            field.accessibilityIdentifier = "container-name"
        }
        guard let field = alert.textFields?.first else { return }
        let confirm = UIAlertAction(title: String(localized: "OK"), style: .default) { [weak field] _ in
            isPresented = false
            guard let text = field?.text, Self.isValid(text) else { return }
            name = text
            create()
        }
        confirm.isEnabled = Self.isValid(name)
        field.addAction(UIAction { [weak field, weak confirm] _ in
            confirm?.isEnabled = Self.isValid(field?.text ?? "")
        }, for: .editingChanged)
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
            isPresented = false
        })
        alert.addAction(confirm)
        visible.present(alert, animated: true)
    }

    private static func isValid(_ text: String) -> Bool {
        text.utf16.count <= 1024 && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
