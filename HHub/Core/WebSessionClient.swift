import Foundation
import WebKit
import SwiftUI

/// Native WebKit ad-blocker rule list + persistent cookie/session bridge so requests
/// execute with the exact same TLS fingerprint and cookies as Safari while loading zero ads.
enum AdBlockRules {
    static let jsonRules = """
    [
        {
            "trigger": {
                "url-filter": ".*",
                "if-domain": [
                    "*exoclick.com", "*juicyads.com", "*trafficjunky.com", "*trafficjunky.net",
                    "*popads.net", "*popcash.net", "*propellerads.com", "*adsterra.com",
                    "*a-ads.com", "*doubleclick.net", "*googlesyndication.com", "*google-analytics.com",
                    "*googletagmanager.com", "*tsyndicate.com", "*realsrv.com", "*magsrv.com",
                    "*pemsrv.com", "*hilltopads.net", "*clickadu.com", "*onclkds.com",
                    "*acint.net", "*adnxs.com", "*ero-advertising.com", "*plugrush.com",
                    "*adtng.com", "*trafficstars.com", "*bidgear.com", "*highperformanceformat.com",
                    "*profitablecpmrate.com", "*highrevenuegate.com", "*outbrain.com", "*taboola.com",
                    "*criteo.com", "*yandex.ru", "*mc.yandex.ru", "*hotjar.com"
                ]
            },
            "action": { "type": "block" }
        },
        {
            "trigger": {
                "url-filter": ".*(popunder|popads|exoclick|juicyads|adservice|banners|doubleclick|syndication|affiliate|/ads/|adserver|interstitial|vast\\.xml).*"
            },
            "action": { "type": "block" }
        },
        {
            "trigger": { "url-filter": ".*" },
            "action": {
                "type": "css-display-none",
                "selector": ".advertisement, .ad-container, .ad-banner, .ads, [id^='ad-'], [class*='ad-slot'], [class*='banner-ad'], iframe[src*='ads'], .promo-banner, .htv-ad, .nhentai-ad, section.advertisement, div[id*='exo'], div[class*='exo'], div[id*='juicy']"
            }
        }
    ]
    """

    static func compile() async -> WKContentRuleList? {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: "hhub-zero-ads-v1",
                    encodedContentRuleList: jsonRules
                ) { ruleList, _ in
                    continuation.resume(returning: ruleList)
                }
            }
        }
    }

    static let antiPopupScript = """
    (function() {
        window.open = function() { return null; };
        document.addEventListener('click', function(e) {
            const a = e.target.closest('a');
            if (a && a.target === '_blank') {
                const href = a.getAttribute('href') || '';
                if (href.startsWith('http') && !href.includes(location.hostname)) {
                    e.preventDefault();
                    e.stopPropagation();
                }
            }
        }, true);
    })();
    """
}

struct WebFetchResult {
    let status: Int
    let body: String
    let finalURL: String?
}

@MainActor
final class WebSessionClient: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let nhentai = WebSessionClient(origin: URL(string: "https://nhentai.net/")!)
    static let hanime = WebSessionClient(origin: URL(string: "https://hanime.tv/")!)
    static let pixiv = WebSessionClient(origin: URL(string: "https://www.pixiv.net/")!)

    let origin: URL
    private var webView: WKWebView?
    private var isBootstrapped = false
    private var bootstrapContinuations: [CheckedContinuation<Void, Never>] = []
    private var ruleListApplied = false

    private init(origin: URL) {
        self.origin = origin
        super.init()
    }

    func invalidateBootstrap() {
        isBootstrapped = false
    }

    private func ensureWebView() async -> WKWebView {
        if let existing = webView {
            return existing
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.mediaTypesRequiringUserActionForPlayback = .all

        let userScript = WKUserScript(
            source: AdBlockRules.antiPopupScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(userScript)

        if !ruleListApplied, let ruleList = await AdBlockRules.compile() {
            config.userContentController.add(ruleList)
            ruleListApplied = true
        }

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        self.webView = wv
        return wv
    }

    /// Loads the origin once in the background so `fetch()` runs with genuine same-origin cookies and TLS.
    func bootstrap(forceReload: Bool = false) async {
        let wv = await ensureWebView()
        if isBootstrapped && !forceReload {
            return
        }
        if forceReload {
            isBootstrapped = false
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            bootstrapContinuations.append(continuation)
            if bootstrapContinuations.count == 1 {
                var request = URLRequest(url: origin)
                request.timeoutInterval = 20
                wv.load(request)

                // Safety timeout so callers never hang forever
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 12_000_000_000)
                    self?.finishBootstrap()
                }
            }
        }
    }

    private func finishBootstrap() {
        isBootstrapped = true
        let pending = bootstrapContinuations
        bootstrapContinuations.removeAll()
        pending.forEach { $0.resume() }
    }

    /// Runs a same-origin `fetch()` inside WKWebView (bypasses URLSession TLS mismatch, zero ads loaded).
    func fetch(
        urlString: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: String? = nil,
        credentials: String = "include"
    ) async throws -> WebFetchResult {
        await bootstrap()
        let wv = await ensureWebView()

        let headersJSON: String
        if let data = try? JSONSerialization.data(withJSONObject: headers),
           let str = String(data: data, encoding: .utf8) {
            headersJSON = str
        } else {
            headersJSON = "{}"
        }

        let js = """
        return await (async () => {
            try {
                const opts = {
                    method: method,
                    credentials: credentials,
                    headers: headers
                };
                if (typeof body !== 'undefined' && body !== null) {
                    opts.body = body;
                }
                const resp = await fetch(url, opts);
                const text = await resp.text();
                return { status: resp.status, body: text, finalURL: resp.url || url };
            } catch (e) {
                return { status: -1, body: String(e), finalURL: url };
            }
        })();
        """

        var args: [String: Any] = [
            "url": urlString,
            "method": method,
            "credentials": credentials,
            "headers": (try? JSONSerialization.jsonObject(with: Data(headersJSON.utf8))) as? [String: String] ?? [:]
        ]
        if let body {
            args["body"] = body
        }

        let result = try await wv.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page)
        guard let dict = result as? [String: Any] else {
            throw NetworkError.httpError(-1)
        }
        let status = dict["status"] as? Int ?? -1
        let text = dict["body"] as? String ?? ""
        let finalURL = dict["finalURL"] as? String
        return WebFetchResult(status: status, body: text, finalURL: finalURL)
    }

    func evaluateJS(_ script: String) async throws -> Any? {
        await bootstrap()
        let wv = await ensureWebView()
        return try await wv.evaluateJavaScript(script)
    }

    func cookies(for domainKeyword: String) async -> [HTTPCookie] {
        let wv = await ensureWebView()
        return await withCheckedContinuation { continuation in
            wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                let filtered = cookies.filter { $0.domain.lowercased().contains(domainKeyword.lowercased()) }
                continuation.resume(returning: filtered)
            }
        }
    }

    func syncCookiesToSharedStorage() async {
        let wv = await ensureWebView()
        await withCheckedContinuation { continuation in
            wv.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                for cookie in cookies {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                wv.evaluateJavaScript("navigator.userAgent") { result, _ in
                    if let ua = result as? String, !ua.isEmpty {
                        NetworkClient.shared.userAgent = ua
                    }
                    continuation.resume()
                }
            }
        }
    }

    /// Loads a URL in the hidden WebView and runs JS extraction once finished (useful for SSR HTML extraction).
    func loadAndExtract(url: URL, waitSeconds: Double = 2.0, js: String) async throws -> Any? {
        let wv = await ensureWebView()
        let loaded = await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            self.loadContinuation = continuation
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            wv.load(req)

            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 14_000_000_000)
                if let cont = self?.loadContinuation {
                    self?.loadContinuation = nil
                    cont.resume(returning: false)
                }
            }
        }
        _ = loaded
        if waitSeconds > 0 {
            try? await Task.sleep(nanoseconds: UInt64(waitSeconds * 1_000_000_000))
        }
        return try await wv.evaluateJavaScript(js)
    }

    private var loadContinuation: CheckedContinuation<Bool, Never>?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishBootstrap()
        if let cont = loadContinuation {
            loadContinuation = nil
            cont.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finishBootstrap()
        if let cont = loadContinuation {
            loadContinuation = nil
            cont.resume(returning: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        finishBootstrap()
        if let cont = loadContinuation {
            loadContinuation = nil
            cont.resume(returning: false)
        }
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
        guard let host = navigationAction.request.url?.host?.lowercased(),
              let originHost = origin.host?.lowercased().replacingOccurrences(of: "www.", with: "") else {
            decisionHandler(.allow)
            return
        }
        let allowed = host == originHost
            || host.hasSuffix(".\(originHost)")
            || host.contains("cloudflare.com")
            || host.contains("challenges.cloudflare.com")
            || host.contains("pixiv.net")
            || host.contains("accounts.pixiv.net")
            || host.contains("hcaptcha.com")
            || host.contains("recaptcha.net")
        decisionHandler(allowed ? .allow : .cancel)
    }
}
