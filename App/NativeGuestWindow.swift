import LCManagerKit
import SwiftUI

private struct NativeGuestWindowKey: EnvironmentKey {
    static let defaultValue: (@MainActor (String) -> Void)? = nil
}

extension EnvironmentValues {
    var openNativeGuestWindow: (@MainActor (String) -> Void)? {
        get { self[NativeGuestWindowKey.self] }
        set { self[NativeGuestWindowKey.self] = newValue }
    }
}

@available(iOS 16.1, *)
struct NativeGuestWindowActions<Content: View>: View {
    @Environment(\.openWindow) private var openWindow
    let content: Content

    var body: some View {
        content.environment(\.openNativeGuestWindow, { ticket in
            openWindow(id: NativeGuestWindow.sceneID, value: ticket)
        })
    }
}

@available(iOS 16.1, *)
struct NativeGuestWindow: View {
    static let sceneID = "hosted-guest"

    @Environment(\.dismiss) private var dismiss
    @State private var failure: String?
    @State private var unavailable = false
    let ticket: String

    var body: some View {
        HostedGuestContent(ticket: ticket, failure: { failure = $0 }, unavailable: { unavailable = true })
            .ignoresSafeArea()
            .overlay {
                if #available(iOS 17, *), unavailable {
                    UnavailableGuestWindow(ticket: ticket)
                } else if let failure = unavailable ? "This guest window is no longer available." : failure {
                    VStack(spacing: 16) {
                        Text(verbatim: failure)
                        Button("Close") { dismiss() }
                            .buttonStyle(.bordered)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                }
            }
    }
}

@available(iOS 17, *)
private struct UnavailableGuestWindow: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @State private var closing = false
    let ticket: String

    var body: some View {
        VStack(spacing: 16) {
            Text("This guest window is no longer available.")
            Button("Close", action: close)
                .buttonStyle(.bordered)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task(id: scenePhase) {
            if scenePhase == .active { close() }
        }
    }

    private func close() {
        guard !closing else { return }
        closing = true
        openWindow(id: "manager")
        dismissWindow(id: NativeGuestWindow.sceneID, value: ticket)
    }
}

@available(iOS 16.1, *)
private struct HostedGuestContent: UIViewControllerRepresentable {
    let ticket: String
    let failure: (String) -> Void
    let unavailable: () -> Void

    func makeCoordinator() -> String { ticket }

    func makeUIViewController(context: Context) -> UIViewController {
        if let controller = HostActionClient().mountNativeWindow(ticket, status: failure) {
            return controller
        }
        Task { @MainActor in
            unavailable()
        }
        return UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: String) {
        HostActionClient().releaseNativeWindow(coordinator)
    }
}
