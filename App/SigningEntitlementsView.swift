import LCManagerKit
import SwiftUI
import UIKit

struct SigningEntitlementsView: View {
    let liveProcess: Bool
    @State private var xml: String?
    @State private var loaded = false

    private var values: [String: Any]? {
        guard let xml, let data = xml.data(using: .utf8) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    var body: some View {
        Form {
            if let xml, let values {
                Section {
                    DetailField(label: "Application Identifier", value: values["application-identifier"] as? String ?? "Unknown")
                    DetailField(label: "Team ID", value: values["com.apple.developer.team-identifier"] as? String ?? "Unknown")
                    DetailField(label: "get-task-allow", value: (values["get-task-allow"] as? Bool) == true ? "Yes" : "No")
                    DetailField(label: "App Groups", value: count(values["com.apple.security.application-groups"]))
                    DetailField(label: "Keychain Access Groups", value: count(values["keychain-access-groups"]))
                }
                Section {
                    Button("Copy Entitlements") { UIPasteboard.general.string = xml }
                    Text(xml).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                }
            } else if loaded {
                Text("Entitlements are unavailable for this build.")
                    .accessibilityIdentifier("host-entitlements-unavailable")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(liveProcess ? "LiveProcess Entitlements" : "LiveContainer Entitlements")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            xml = HostActionClient().signingEntitlements(liveProcess: liveProcess)
            loaded = true
        }
    }

    private func count(_ value: Any?) -> String {
        ((value as? [String])?.count ?? 0).formatted()
    }
}
