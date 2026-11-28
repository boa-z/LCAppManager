import SwiftUI
@preconcurrency import WebKit

struct GuestLinkBrowser: View {
    struct Address: Identifiable {
        let url: URL
        var id: URL { url }
    }

    let address: Address
    let followLink: (URL) -> Void
    @StateObject private var page = Page()
    @State private var pendingLink: URL?
    @State private var confirmsLink = false
    @State private var sharesPage = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var currentURL: URL { page.url ?? address.url }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                control("Close", icon: "xmark") { dismiss() }
                VStack(spacing: 3) {
                    Text(verbatim: page.title ?? currentURL.host ?? currentURL.absoluteString)
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Label {
                        Text(verbatim: currentURL.host ?? currentURL.absoluteString)
                    } icon: {
                        if currentURL.scheme == "https" { Image(systemName: "lock.fill") }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 12)
                .background(.regularMaterial, in: Capsule())
                control(page.loading ? "Stop Loading" : "Reload", icon: page.loading ? "xmark" : "arrow.clockwise") {
                    if page.loading { page.webView.stopLoading() } else { page.webView.reload() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            WebContent(webView: page.webView)
                .overlay(alignment: .top) {
                    if page.loading { ProgressView(value: page.progress).allowsHitTesting(false) }
                }

            HStack {
                control("Back", icon: "chevron.backward") { page.webView.goBack() }
                    .disabled(!page.canGoBack)
                Spacer()
                control("Forward", icon: "chevron.forward") { page.webView.goForward() }
                    .disabled(!page.canGoForward)
                Spacer()
                control("Share", icon: "square.and.arrow.up") { sharesPage = true }
                Spacer()
                control("Open in Browser", icon: "safari") { openURL(currentURL) }
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: 420)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color(uiColor: .systemBackground))
        .accessibilityIdentifier("guest-link-browser")
        .task(id: address.id) {
            page.onLink = { url in
                pendingLink = url
                confirmsLink = true
            }
            page.webView.load(URLRequest(url: address.url))
        }
        .alert(pendingLink?.scheme?.lowercased() == "itms-services" ? Text("Install App") : Text("Run App"),
               isPresented: $confirmsLink, presenting: pendingLink) { link in
            Button(link.scheme?.lowercased() == "itms-services" ? LocalizedStringKey("Install") : "Run") {
                followLink(link)
            }
            Button("Cancel", role: .cancel) { pendingLink = nil }
        } message: { link in
            Text(verbatim: link.absoluteString)
        }
        .sheet(isPresented: $sharesPage) {
            SharePage(url: currentURL)
        }
    }

    private func control(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
    }

    private struct WebContent: UIViewRepresentable {
        let webView: WKWebView

        func makeUIView(context: Context) -> WKWebView { webView }

        func updateUIView(_ uiView: WKWebView, context: Context) {}
    }

    private struct SharePage: UIViewControllerRepresentable {
        let url: URL

        func makeUIViewController(context: Context) -> UIActivityViewController {
            UIActivityViewController(activityItems: [url], applicationActivities: nil)
        }

        func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
    }

    @MainActor
    private final class Page: NSObject, ObservableObject, WKNavigationDelegate {
        let webView = WKWebView()
        var onLink: ((URL) -> Void)?
        @Published private(set) var url: URL?
        @Published private(set) var title: String?
        @Published private(set) var loading = false
        @Published private(set) var progress = 0.0
        @Published private(set) var canGoBack = false
        @Published private(set) var canGoForward = false
        private var observations: [NSKeyValueObservation] = []

        override init() {
            super.init()
            webView.navigationDelegate = self
            webView.allowsBackForwardNavigationGestures = true
            observations = [
                webView.observe(\.url) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
                webView.observe(\.title) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
                webView.observe(\.isLoading) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
                webView.observe(\.estimatedProgress) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
                webView.observe(\.canGoBack) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
                webView.observe(\.canGoForward) { [weak self] _, _ in Task { @MainActor in self?.refresh() } },
            ]
        }

        private func refresh() {
            url = webView.url
            title = webView.title
            loading = webView.isLoading
            progress = webView.estimatedProgress
            canGoBack = webView.canGoBack
            canGoForward = webView.canGoForward
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
            -> WKNavigationActionPolicy {
            guard let url = navigationAction.request.url, let scheme = url.scheme?.lowercased() else {
                return .cancel
            }
            switch scheme {
            case "http", "https", "about":
                if navigationAction.targetFrame == nil {
                    webView.load(navigationAction.request)
                    return .cancel
                }
                return .allow
            default:
                if navigationAction.navigationType == .linkActivated,
                   navigationAction.targetFrame?.isMainFrame != false {
                    onLink?(url)
                }
                return .cancel
            }
        }
    }
}
