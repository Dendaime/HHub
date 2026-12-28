import SwiftUI
import WebKit

struct CloudflareWebView: UIViewRepresentable {
    let url: URL
    let onSolved: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSolved: onSolved)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = NetworkClient.shared.userAgent
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onSolved: () -> Void
        private var didFinish = false

        init(onSolved: @escaping () -> Void) {
            self.onSolved = onSolved
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                let hasClearance = cookies.contains { $0.name == "cf_clearance" }
                if hasClearance && !self.didFinish {
                    self.didFinish = true
                    webView.evaluateJavaScript("navigator.userAgent") { result, _ in
                        if let ua = result as? String, !ua.isEmpty {
                            NetworkClient.shared.userAgent = ua
                        }
                        DispatchQueue.main.async {
                            self.onSolved()
                        }
                    }
                }
            }
        }
    }
}
