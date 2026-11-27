import LCManagerKit
import UIKit

@MainActor
enum UninstallReview {
    static func deleteData(for app: LCManagedApp) async -> Bool? {
        guard let presenter = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil })?
            .keyWindow?.rootViewController,
            await confirm("Uninstall App?", message: "Uninstall \(app.name) from LiveContainer?",
                          action: "Uninstall", cancel: "Cancel", on: presenter) == true else {
            return nil
        }
        guard !app.containers.isEmpty else { return false }
        return await confirm("Delete App Data?", message: "Remove the data and Keychain items for \(app.name)?",
                             action: "Delete Data", cancel: "Keep Data", on: presenter)
    }

    private static func confirm(_ title: String, message: String, action: String, cancel: String,
                                on presenter: UIViewController) async -> Bool? {
        guard presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil else { return nil }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            func finish(_ choice: Bool, alert: UIAlertController?) {
                guard let alert else {
                    continuation.resume(returning: nil)
                    return
                }
                alert.dismiss(animated: true) {
                    continuation.resume(returning: choice)
                }
            }
            alert.addAction(UIAlertAction(title: action, style: .destructive) { [weak alert] _ in
                finish(true, alert: alert)
            })
            alert.addAction(UIAlertAction(title: cancel, style: .cancel) { [weak alert] _ in
                finish(false, alert: alert)
            })
            presenter.present(alert, animated: true)
        }
    }
}
