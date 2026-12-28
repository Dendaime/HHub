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
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.customUserAgent = NetworkClient.shared.userAgent
        context.coordinator.webView = webView
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func syncCookiesAndFinish(from webView: WKWebView?, completion: @escaping () -> Void) {
        guard let webView else {
            completion()
            return
        }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            for cookie in cookies {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
            webView.evaluateJavaScript("navigator.userAgent") { result, _ in
                if let ua = result as? String, !ua.isEmpty {
                    NetworkClient.shared.userAgent = ua
                }
                DispatchQueue.main.async {
                    completion()
                }
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let onSolved: () -> Void
        weak var webView: WKWebView?
        private var didFinish = false

        init(onSolved: @escaping () -> Void) {
            self.onSolved = onSolved
        }

        // Block all popups / new windows (zero ads)
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            return nil
        }

        // Only allow nhentai.net and Cloudflare challenge hosts
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let host = navigationAction.request.url?.host?.lowercased() else {
                decisionHandler(.allow)
                return
            }
            let allowed = host == "nhentai.net"
                || host.hasSuffix(".nhentai.net")
                || host.contains("cloudflare.com")
                || host.contains("challenges.cloudflare.com")
            decisionHandler(allowed ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !didFinish else { return }
            let js = "document.querySelector('.gallery') !== null"
            webView.evaluateJavaScript(js) { [weak self] result, _ in
                guard let self, !self.didFinish else { return }
                let hasGalleries = (result as? Bool) == true
                if hasGalleries {
                    self.didFinish = true
                    CloudflareWebView.syncCookiesAndFinish(from: webView) {
                        self.onSolved()
                    }
                }
            }
        }
    }
}
