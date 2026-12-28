import SwiftUI
import WebKit

struct CloudflareWebView: UIViewRepresentable {
    let url: URL
    let allowedHostSuffix: String
    var autoCloseConditionJS: String? = nil
    let onSolved: () -> Void

    init(
        url: URL,
        allowedHostSuffix: String = "nhentai.net",
        autoCloseConditionJS: String? = nil,
        onSolved: @escaping () -> Void
    ) {
        self.url = url
        self.allowedHostSuffix = allowedHostSuffix
        self.autoCloseConditionJS = autoCloseConditionJS
        self.onSolved = onSolved
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            allowedHostSuffix: allowedHostSuffix,
            autoCloseConditionJS: autoCloseConditionJS,
            onSolved: onSolved
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.userContentController.addUserScript(
            WKUserScript(
                source: AdBlockRules.antiPopupScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView

        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "hhub-zero-ads-v1",
            encodedContentRuleList: AdBlockRules.jsonRules
        ) { ruleList, _ in
            if let ruleList {
                webView.configuration.userContentController.add(ruleList)
            }
            webView.load(URLRequest(url: url))
        }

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
        let allowedHostSuffix: String
        let autoCloseConditionJS: String?
        let onSolved: () -> Void
        weak var webView: WKWebView?
        private var didFinish = false

        init(allowedHostSuffix: String, autoCloseConditionJS: String?, onSolved: @escaping () -> Void) {
            self.allowedHostSuffix = allowedHostSuffix
            self.autoCloseConditionJS = autoCloseConditionJS
            self.onSolved = onSolved
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let host = navigationAction.request.url?.host?.lowercased() else {
                decisionHandler(.allow)
                return
            }
            let allowed = host == allowedHostSuffix
                || host.hasSuffix(".\(allowedHostSuffix)")
                || host.contains("cloudflare.com")
                || host.contains("challenges.cloudflare.com")
                || host.contains("hcaptcha.com")
                || host.contains("recaptcha.net")
                || host.contains("accounts.pixiv.net")
            decisionHandler(allowed ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !didFinish, let checkJS = autoCloseConditionJS else { return }
            webView.evaluateJavaScript(checkJS) { [weak self] result, _ in
                guard let self, !self.didFinish else { return }
                if (result as? Bool) == true {
                    self.didFinish = true
                    CloudflareWebView.syncCookiesAndFinish(from: webView) {
                        self.onSolved()
                    }
                }
            }
        }
    }
}
