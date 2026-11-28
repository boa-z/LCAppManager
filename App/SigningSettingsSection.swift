import LCManagerKit
import SwiftUI
import UniformTypeIdentifiers

struct SigningSettingsSection<Content: View>: View {
    @Binding var status: HostSigningStatus?
    @ViewBuilder let content: (SigningSettingsRows) -> Content
    @State private var choosesCertificate = false
    @State private var isCertificatePickerOnScreen = false
    @State private var showsPassword = false
    @State private var confirmsRemoval = false
    @State private var failed = false
    @State private var certificateReadFailed = false
    @State private var certificate: Data?
    @State private var password = ""
    @State private var importRejected = false

    var body: some View {
        content(SigningSettingsRows(status: status, chooseCertificate: chooseCertificate,
                                    confirmRemoval: { confirmsRemoval = true }))
            .sheet(isPresented: $choosesCertificate, onDismiss: certificatePickerDidDismiss) {
                CopiedDocumentPicker(types: [UTType(filenameExtension: "p12") ?? .data], select: readCertificate)
            }
            .sheet(isPresented: $showsPassword, onDismiss: clearImport) {
                NavigationView {
                    Form {
                        SecureField("Certificate Password", text: $password)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                        if importRejected {
                            Text("Check that the certificate is a valid PKCS#12 file and the password is correct.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .navigationTitle("Import Certificate")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showsPassword = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Import", action: importCertificate).disabled(password.utf16.count > 1024)
                        }
                    }
                }
                .navigationViewStyle(.stack)
            }
            .confirmationDialog("Remove Certificate?", isPresented: $confirmsRemoval, titleVisibility: .visible) {
                Button("Remove Certificate", role: .destructive, action: removeCertificate)
                Button("Cancel", role: .cancel) {}
            }
            .alert("Couldn’t Update Certificate", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check that the certificate is a valid PKCS#12 file and the password is correct.")
            }
    }

    private func chooseCertificate() {
        isCertificatePickerOnScreen = true
        choosesCertificate = true
    }

    private func readCertificate(_ url: URL?) {
        defer {
            choosesCertificate = false
            if !isCertificatePickerOnScreen { presentCertificateResult() }
        }
        guard let url else { return }
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        let copied = url.resolvingSymlinksInPath()
        defer {
            if copied.path.hasPrefix(temporary + "/") { try? FileManager.default.removeItem(at: copied) }
        }
        do {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount: 1_048_577), !data.isEmpty, data.count <= 1_048_576 else {
                certificateReadFailed = true
                return
            }
            certificate = data
        } catch {
            certificateReadFailed = true
        }
    }

    private func certificatePickerDidDismiss() {
        isCertificatePickerOnScreen = false
        presentCertificateResult()
    }

    private func presentCertificateResult() {
        if certificateReadFailed {
            certificateReadFailed = false
            failed = true
        } else {
            showsPassword = certificate != nil
        }
    }

    private func importCertificate() {
        guard let certificate else { return }
        if let updated = HostActionClient().importSigningCertificate(certificate, password: password) {
            status = updated
            showsPassword = false
        } else {
            importRejected = true
        }
    }

    private func removeCertificate() {
        if let updated = HostActionClient().removeSigningCertificate() {
            status = updated
        } else {
            failed = true
        }
    }

    private func clearImport() {
        certificate = nil
        password = ""
        importRejected = false
    }
}

struct SigningSettingsRows: View {
    let status: HostSigningStatus?
    let chooseCertificate: () -> Void
    let confirmRemoval: () -> Void

    var body: some View {
        if let status {
            Section("JITLess") {
                if status.canManageCertificate {
                    if status.certificatePresent {
                        Button("Remove Certificate", role: .destructive, action: confirmRemoval)
                    } else {
                        Button("Import Certificate", action: chooseCertificate)
                    }
                }
                NavigationLink("JITLess Diagnose") { SigningDiagnosticsView() }
                    .accessibilityIdentifier("host-jitless-diagnose")
            }
        }
    }
}
