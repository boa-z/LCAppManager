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
    let ticket: String

    var body: some View {
        HostedGuestContent(ticket: ticket) { failure = $0 }
            .ignoresSafeArea()
            .overlay {
                if let failure {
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

@available(iOS 16.1, *)
private struct HostedGuestContent: UIViewControllerRepresentable {
    let ticket: String
    let failure: (String) -> Void

    func makeCoordinator() -> String { ticket }

    func makeUIViewController(context: Context) -> UIViewController {
        if let controller = HostActionClient().mountNativeWindow(ticket, status: failure) {
            return controller
        }
        Task { @MainActor in
            failure("This guest window is no longer available.")
        }
        return UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: UIViewController, coordinator: String) {
        HostActionClient().releaseNativeWindow(coordinator)
    }
}
