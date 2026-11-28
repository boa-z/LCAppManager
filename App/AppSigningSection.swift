import LCManagerKit
import SwiftUI

struct AppSigningSection: View {
    let app: LCManagedApp
    @Binding var isSaving: Bool
    let reload: () async -> Void
    @State private var availability: HostActionClient.AppSigningState?
    @State private var isSigning = false
    @State private var confirmsUnsigned = false
    @State private var showsResult = false
    @State private var result: HostActionClient.AppSigningResult?
    private let host = HostActionClient()

    var body: some View {
        Group {
            if let availability {
                Section {
                    Button("Force Sign", action: requestSigning)
                        .disabled(availability.busy || isSigning)
                } footer: {
                    Text("Try to sign again if this app failed to launch with error like 'Invalid Signature'. If this still doesn't work, renew JIT-Less certificate.")
                }
            }
        }
        .task(id: app) {
            while !Task.isCancelled {
                availability = host.appSigningState(for: app)
                guard availability?.busy == true else { break }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .alert("Force Sign", isPresented: $confirmsUnsigned) {
            Button("OK") { sign(confirmedUnsigned: true) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This app is not signed, do you want to sign it anyway?")
        }
        .alert("Error", isPresented: $showsResult) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(resultMessage)
        }
    }

    private var resultMessage: LocalizedStringKey {
        switch result {
        case .skipped: "LiveContainer skipped signing. Check the Host certificate and whether the app is 32-bit."
        case .changed: "The app’s signing settings changed. Review them and try again."
        case .busy: "The app or LiveContainer is busy. Close any running copy and try again."
        case .unavailable: "LiveContainer couldn’t prepare this app for signing."
        case .failed: "LiveContainer couldn’t sign this app. Check the Host’s signing configuration."
        case .signed, nil: ""
        }
    }

    private func requestSigning() {
        guard let current = host.appSigningState(for: app) else {
            result = .unavailable
            showsResult = true
            return
        }
        availability = current
        if current.busy {
            result = .busy
            showsResult = true
        } else if current.requiresConfirmation {
            confirmsUnsigned = true
        } else {
            sign(confirmedUnsigned: false)
        }
    }

    private func sign(confirmedUnsigned: Bool) {
        guard !isSigning else { return }
        isSigning = true
        isSaving = true
        Task {
            let outcome = await host.forceSign(app, confirmedUnsigned: confirmedUnsigned) { _ in }
            availability = host.appSigningState(for: app)
            await reload()
            isSigning = false
            isSaving = false
            result = outcome
            showsResult = outcome != .signed
        }
    }
}
