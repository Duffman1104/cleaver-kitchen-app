import SwiftUI
import WebKit

/// Holds the live `WKWebView` so SwiftUI button actions (back/forward/go,
/// and reading the current page for import) can reach it — `WebView` itself
/// is a value type recreated on every body evaluation, so it can't hold
/// that reference.
@MainActor
final class WebViewStore: ObservableObject {
    @Published var url: URL?
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var canGoForward = false
    weak var webView: WKWebView?
}

struct WebView: UIViewRepresentable {
    @ObservedObject var store: WebViewStore

    func makeUIView(context: Context) -> WKWebView {
        // A bare `WKWebView` identifies itself without the "Version/… Safari/…"
        // token, which X's web app treats as an unsupported browser and
        // renders nothing for. Adding the token makes the in-app browser
        // look like Safari to every site (the user's own session and
        // cookies are still the only credentials involved).
        let configuration = WKWebViewConfiguration()
        let osVersion = UIDevice.current.systemVersion.split(separator: ".").prefix(2).joined(separator: ".")
        configuration.applicationNameForUserAgent = "Version/\(osVersion) Mobile/15E148 Safari/604.1"
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        store.webView = webView
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let store: WebViewStore

        init(store: WebViewStore) {
            self.store = store
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            store.isLoading = true
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            store.url = webView.url
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            store.isLoading = false
            store.url = webView.url
            store.canGoBack = webView.canGoBack
            store.canGoForward = webView.canGoForward
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            store.isLoading = false
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            store.isLoading = false
        }
    }
}
