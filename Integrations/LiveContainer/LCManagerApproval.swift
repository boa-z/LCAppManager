import Foundation
import SwiftUI

struct LCManagerApproval: ViewModifier {
    let dispatch: (URL) -> Void
    let showError: (String) -> Void
    @EnvironmentObject private var model: SharedModel
    @State private var request: PendingRequest?
    @State private var approvedRequest: PendingRequest?

    func body(content: Content) -> some View {
        content
            .task { request = PendingRequest.take() }
            .sheet(item: $request, onDismiss: installOrLaunchApprovedRequest) { pending in
                VStack(alignment: .leading, spacing: 16) {
                    Text(pending.title).font(.title2.bold())
                    Text(pending.summary)
                    Button("Continue in LiveContainer") {
                        approvedRequest = pending
                        request = nil
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Cancel", role: .cancel) {
                        pending.discardStagedArchive()
                        request = nil
                    }
                }
                .padding()
                .interactiveDismissDisabled(pending.hasStagedArchive)
            }
    }

    private func installOrLaunchApprovedRequest() {
        guard let pending = approvedRequest else { return }
        approvedRequest = nil
        approve(pending)
    }

    private func approve(_ pending: PendingRequest) {
        guard pending.isCurrent else {
            pending.discardStagedArchive()
            showError("The LCAppManager request expired.")
            return
        }
        switch pending.action {
        case .installLocal(let archive, _):
            guard model.multiLCStatus != 2,
                  let values = try? archive.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink == false else {
                pending.discardStagedArchive()
                showError("The staged IPA is unavailable in the primary LiveContainer instance.")
                return
            }
            dispatch(archive)
        case .install(let url):
            guard model.multiLCStatus != 2 else {
                showError("Open the primary LiveContainer instance to install apps.")
                return
            }
            var route = URLComponents()
            route.scheme = "livecontainer"
            route.host = "install"
            route.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
            if let url = route.url {
                dispatch(url)
            }
        case .launch(let name, let directory, let identifier, let shared):
            guard let app = model.apps.first(where: {
                $0.appInfo.relativeBundlePath == directory && $0.bundleIdentifier == identifier
                    && $0.uiIsShared == shared && !$0.appInfo.isHidden && !$0.appInfo.isLocked
            }) else {
                showError("The app requested by LCAppManager is unavailable.")
                return
            }
            guard app.displayName == name else {
                showError("The app requested by LCAppManager changed. Send a new request.")
                return
            }
            Task {
                do {
                    try await app.runApp()
                } catch {
                    showError(error.localizedDescription)
                }
            }
        }
    }

    private struct PendingRequest: Identifiable {
        enum Action {
            case install(URL)
            case installLocal(URL, String)
            case launch(name: String, directory: String, identifier: String, shared: Bool)
        }

        let id = UUID()
        let action: Action
        let issuedAt: Date

        var isCurrent: Bool { (0..<600).contains(Date.now.timeIntervalSince(issuedAt)) }

        var hasStagedArchive: Bool {
            if case .installLocal = action { return true }
            return false
        }

        var title: String {
            switch action {
            case .install, .installLocal: "Install request from LCAppManager"
            case .launch: "Launch request from LCAppManager"
            }
        }

        var summary: String {
            switch action {
            case .installLocal(_, let name):
                name
            case .install(let url):
                url.host ?? url.absoluteString
            case .launch(let name, _, _, let shared):
                "\(name) · \(shared ? "Shared" : "Private")"
            }
        }

        func discardStagedArchive() {
            if case .installLocal(let archive, _) = action {
                try? FileManager.default.removeItem(at: archive)
            }
        }

        static func take() -> Self? {
            let defaults = UserDefaults.standard
            let key = "LCManagerPendingRequestV1"
            guard let data = defaults.dictionary(forKey: key) else { return nil }
            defaults.removeObject(forKey: key)
            guard let issuedAt = data["issuedAt"] as? Date else { return nil }
            let action: Action
            switch data["kind"] as? String {
            case "installLocal":
                guard let identifier = data["id"] as? String, let uuid = UUID(uuidString: identifier),
                      let name = data["name"] as? String,
                      let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                    return nil
                }
                let archive = documents.appendingPathComponent("Inbox", isDirectory: true)
                    .appendingPathComponent("LCManager-\(uuid.uuidString).ipa")
                action = .installLocal(archive, name)
            case "install":
                guard let address = data["url"] as? String,
                      let parts = URLComponents(string: address),
                      parts.scheme?.lowercased() == "https", parts.host?.isEmpty == false,
                      parts.user == nil, parts.password == nil, let url = parts.url else { return nil }
                action = .install(url)
            case "launch":
                guard let name = data["name"] as? String, let directory = data["directory"] as? String,
                      let identifier = data["bundleIdentifier"] as? String,
                      let scope = data["scope"] as? String, scope == "private" || scope == "shared" else { return nil }
                action = .launch(name: name, directory: directory, identifier: identifier, shared: scope == "shared")
            default:
                return nil
            }
            let pending = Self(action: action, issuedAt: issuedAt)
            guard pending.isCurrent else {
                pending.discardStagedArchive()
                return nil
            }
            return pending
        }
    }
}
