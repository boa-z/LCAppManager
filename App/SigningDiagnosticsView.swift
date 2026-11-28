import LCManagerKit
import SwiftUI

struct SigningDiagnosticsView: View {
    @State private var status: HostSigningStatus?
    @State private var check: HostSigningCheck?
    @State private var busy = false
    @State private var testMessage: LocalizedStringKey?

    var body: some View {
        Form {
            if let status {
                Section {
                    DetailField(label: "Bundle ID", value: status.bundleIdentifier)
                    DetailField(label: "App Group ID", value: status.groupIdentifier ?? "Unknown")
                    DetailField(label: "App Group Accessible", value: status.groupAccessible ? "Yes" : "No")
                    DetailField(label: "Store", value: status.store)
                    NavigationLink("LiveContainer Entitlements") { SigningEntitlementsView(liveProcess: false) }
                    if status.canManageCertificate {
                        NavigationLink("LiveProcess Entitlements") { SigningEntitlementsView(liveProcess: true) }
                    }
                }
                Section {
                    DetailField(label: "Certificate Data Found", value: status.certificatePresent ? "Yes" : "No")
                    DetailField(label: "Certificate Password Found", value: status.passwordPresent ? "Yes" : "No")
                    DetailField(label: "Certificate Last Updated", value: status.updated?.formatted() ?? "Unknown")
                    if status.certificatePresent {
                        DetailField(label: "Expected Team ID", value: status.teamIdentifier ?? "Unknown")
                        DetailField(label: "Certificate Team ID", value: check?.teamIdentifier ?? "Unknown")
                        DetailField(label: "Certificate Status", value: certificateResult)
                        DetailField(label: "Certificate Valid Until", value: check?.expiration?.formatted() ?? "Unknown")
                    }
                }
                Section {
                    Button("Check Certificate", action: checkCertificate)
                        .disabled(busy || !status.certificatePresent || !status.passwordPresent)
                    Button("Test JITLess Mode", action: testJITLess)
                        .disabled(busy || !status.certificatePresent || !status.passwordPresent)
                    if busy { ProgressView() }
                    if let testMessage { Text(testMessage).foregroundStyle(.secondary) }
                    if let help = URL(string: "https://livecontainer.github.io/docs/faq/jit-less-mode-setup") {
                        Link("Get Help", destination: help)
                    }
                }
            } else {
                Text("Signing diagnostics are unavailable.")
            }
        }
        .navigationTitle("JITLess Diagnose")
        .navigationBarTitleDisplayMode(.inline)
        .task { refresh() }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(action: refresh) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(busy)
            }
        }
    }

    private var certificateResult: String {
        switch check?.certificateStatus {
        case 0: "Valid"
        case 1: "Revoked"
        case nil: "Not Checked"
        default: "Unknown"
        }
    }

    private func refresh() {
        status = HostActionClient().signingStatus()
        check = nil
        testMessage = nil
    }

    private func checkCertificate() {
        busy = true
        Task {
            check = await HostActionClient().signingCheck(test: false)
            busy = false
        }
    }

    private func testJITLess() {
        busy = true
        testMessage = nil
        Task {
            let result = await HostActionClient().signingCheck(test: true)
            testMessage = result?.testPassed == true ? "JITLess test passed." : "JITLess test failed."
            busy = false
        }
    }
}
