import SwiftUI
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?
    init(_ delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
final class SiteWebController: NSObject, ObservableObject {
    let site: HubSite

    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var progress: Double = 0
    @Published var currentURL: URL?
    @Published var blockedCount = 0
    @Published var isReady = false

    let webView: WKWebView
    private var observations: [NSKeyValueObservation] = []
    private var hasLoadedInitial = false

    init(site: HubSite) {
        self.site = site

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        let userScript = WKUserScript(
            source: ZeroAdsEngine.shieldScript(for: site),
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(userScript)

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = .black
        wv.scrollView.backgroundColor = .black
        wv.scrollView.keyboardDismissMode = .onDrag
        self.webView = wv

        super.init()

        let handler = WeakScriptMessageHandler(self)
        wv.configuration.userContentController.add(handler, name: ZeroAdsEngine.messageHandlerName)
        wv.navigationDelegate = self
        wv.uiDelegate = self

        let refresh = UIRefreshControl()
        refresh.tintColor = UIColor.systemPink
        refresh.addTarget(self, action: #selector(handleRefresh(_:)), for: .valueChanged)
        wv.scrollView.refreshControl = refresh

        setupObservers()
    }

    deinit {
        observations.forEach { $0.invalidate() }
    }

    private func setupObservers() {
        observations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.canGoBack = wv.canGoBack }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.canGoForward = wv.canGoForward }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in
                    self?.isLoading = wv.isLoading
                    if !wv.isLoading {
                        wv.scrollView.refreshControl?.endRefreshing()
                    }
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.progress = wv.estimatedProgress }
            },
            webView.observe(\.url, options: [.new]) { [weak self] wv, _ in
                Task { @MainActor in self?.currentURL = wv.url }
            }
        ]
    }

    /// Compiles and installs the native C++ WKContentRuleList BEFORE loading the first URL
    /// so zero ad requests ever escape on initial load.
    func loadIfNeeded() {
        guard !hasLoadedInitial else { return }
        hasLoadedInitial = true
        Task {
            if let ruleList = await ZeroAdsEngine.compileRuleList() {
                webView.configuration.userContentController.add(ruleList)
            }
            isReady = true
            webView.load(URLRequest(url: site.homeURL))
        }
    }

    @objc private func handleRefresh(_ sender: UIRefreshControl) {
        webView.reload()
    }

    func goBack() {
        if webView.canGoBack { webView.goBack() }
    }

    func goForward() {
        if webView.canGoForward { webView.goForward() }
    }

    func reload() {
        webView.reload()
    }

    func goHome() {
        webView.load(URLRequest(url: site.homeURL))
    }

    func loadURL(_ url: URL) {
        guard site.isAllowedNavigationURL(url) else {
            blockedCount += 1
            return
        }
        webView.load(URLRequest(url: url))
    }

    /// Reads the live SPA URL from Pixiv and parses the current tag, subtype, and age mode.
    func resolvePixivTagContext() async -> PixivTagContext? {
        guard site == .pixiv else { return nil }
        let href = (try? await webView.evaluateJavaScript("window.location.href") as? String)
            ?? currentURL?.absoluteString
            ?? site.homeURL.absoluteString
        return PixivTagContext.parse(from: href)
    }

    /// Applies or clears Pixiv's free `users入り` popularity filter while preserving subtype, mode (R-18/SFW), and s_mode.
    func applyPixivPopularityTier(_ suffix: String?) {
        guard site == .pixiv else { return }
        Task {
            if let ctx = await resolvePixivTagContext(), let target = ctx.tagURL(withTier: suffix) {
                loadURL(target)
                return
            }
            // Fallback if not currently on a tag page
            let term = suffix ?? "オリジナル"
            if let encoded = term.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let url = URL(string: "https://www.pixiv.net/en/tags/\(encoded)/artworks") {
                loadURL(url)
            }
        }
    }

    /// Quick jump for nHentai numeric gallery codes (`177013`) or page numbers (`p6458`).
    func handleNHentaiQuickJump(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleaned = trimmed.replacingOccurrences(of: "#", with: "")
        if cleaned.hasPrefix("p"), let page = Int(cleaned.dropFirst()), page >= 1 {
            if let url = URL(string: "https://nhentai.net/?page=\(page)") {
                loadURL(url)
            }
            return
        }
        if let number = Int(cleaned) {
            if number >= 10000, let url = URL(string: "https://nhentai.net/g/\(number)/") {
                loadURL(url)
            } else if number >= 1, let url = URL(string: "https://nhentai.net/?page=\(number)") {
                loadURL(url)
            }
        }
    }
}

extension SiteWebController: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.name == ZeroAdsEngine.messageHandlerName {
            blockedCount += 1
        }
    }
}

extension SiteWebController: WKNavigationDelegate, WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        // Hard-block all popups/new windows. If it's a legitimate same-site link, open in place.
        if let url = navigationAction.request.url, site.isAllowedNavigationURL(url) {
            webView.load(URLRequest(url: url))
        } else {
            blockedCount += 1
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        // Strict firewall for top-level navigation AND target="_blank" links
        let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true
        if isMainFrame {
            if site.isAllowedNavigationURL(url) {
                decisionHandler(.allow)
            } else {
                blockedCount += 1
                decisionHandler(.cancel)
            }
            return
        }

        // Subframe firewall: block known ad domains immediately
        if let host = url.host?.lowercased(), !site.isAllowedNavigationURL(url) {
            let blockedSubframe = ZeroAdsEngine.adDomainSuffixes.contains { suffix in
                host == suffix || host.hasSuffix(".\(suffix)")
            }
            if blockedSubframe {
                blockedCount += 1
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Re-run cleanup pass right after navigation completes (handles SPAs like Hanime/Pixiv)
        webView.evaluateJavaScript("window.dispatchEvent(new Event('hhub-cleanup'));", completionHandler: nil)
    }
}

private struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView {
        webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct HubSiteScreen: View {
    @ObservedObject var controller: SiteWebController
    @State private var isFullscreen = false
    @State private var showShieldInfo = false
    @State private var showQuickJump = false
    @State private var quickJumpText = ""
    @State private var pixivPopContext: PixivTagContext?
    @State private var showNoTagAlert = false
    @State private var fabOffset: CGSize = .zero
    @GestureState private var fabDragDelta: CGSize = .zero

    private func openPixivPopularitySorter() {
        Task {
            if let ctx = await controller.resolvePixivTagContext() {
                pixivPopContext = ctx
            } else {
                showNoTagAlert = true
            }
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                if !isFullscreen {
                    topBar
                }

                if controller.isLoading && controller.progress < 1.0 {
                    ProgressView(value: max(0.05, controller.progress))
                        .progressViewStyle(.linear)
                        .tint(.pink)
                        .frame(height: 2)
                }

                if controller.isReady {
                    WebViewContainer(webView: controller.webView)
                        .ignoresSafeArea(edges: isFullscreen ? .bottom : [])
                } else {
                    ZStack {
                        Color.black
                        ProgressView("Activando escudo 0 publicidad...")
                            .tint(.pink)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .background(Color.black)

            if isFullscreen {
                VStack(spacing: 8) {
                    if controller.site == .pixiv {
                        Button {
                            openPixivPopularitySorter()
                        } label: {
                            Image(systemName: "flame.fill")
                                .font(.caption.bold())
                                .padding(9)
                                .background(Color.pink.opacity(0.78), in: Circle())
                                .foregroundStyle(.white)
                        }
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreen = false
                            fabOffset = .zero
                        }
                    } label: {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.caption.bold())
                            .padding(9)
                            .background(.ultraThinMaterial, in: Circle())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
                .opacity(0.8)
                .padding(.bottom, 18)
                .padding(.trailing, 14)
                .offset(
                    x: fabOffset.width + fabDragDelta.width,
                    y: fabOffset.height + fabDragDelta.height
                )
                .gesture(
                    DragGesture()
                        .updating($fabDragDelta) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            fabOffset.width += value.translation.width
                            fabOffset.height += value.translation.height
                        }
                )
            }
        }
        .toolbar(isFullscreen ? .hidden : .visible, for: .tabBar)
        .onAppear {
            controller.loadIfNeeded()
        }
        .alert("Escudo 0 Publicidad", isPresented: $showShieldInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Se bloquearon \(controller.blockedCount) anuncios, popups, trackers o redirecciones en \(controller.site.title).")
        }
        .alert("Abre un tag primero", isPresented: $showNoTagAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Entra o busca un tag en Pixiv (ej. pokemon) y vuelve a tocar Pop para ordenar por likes.")
        }
        .alert("Ir a código o página", isPresented: $showQuickJump) {
            TextField("Ej: 177013 o p6458", text: $quickJumpText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Ir") {
                controller.handleNHentaiQuickJump(quickJumpText)
                quickJumpText = ""
            }
            Button("Cancelar", role: .cancel) {
                quickJumpText = ""
            }
        }
        .sheet(isPresented: Binding(
            get: { pixivPopContext != nil },
            set: { if !$0 { pixivPopContext = nil } }
        )) {
            if let ctx = pixivPopContext {
                PixivPopularitySheet(
                    webView: controller.webView,
                    context: ctx
                ) { artworkURL in
                    controller.loadURL(artworkURL)
                }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { controller.goBack() } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
            }
            .disabled(!controller.canGoBack)

            Button { controller.goForward() } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
            }
            .disabled(!controller.canGoForward)

            Button { controller.goHome() } label: {
                Image(systemName: "house")
                    .font(.subheadline.weight(.medium))
            }

            Spacer(minLength: 4)

            // Live Ad-Block shield counter
            Button {
                showShieldInfo = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "shield.checkmark.fill")
                        .foregroundStyle(.green)
                    Text("\(controller.blockedCount)")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color(white: 0.16), in: Capsule())
            }
            .buttonStyle(.plain)

            // Site-specific power buttons
            if controller.site == .pixiv {
                Menu {
                    Button {
                        openPixivPopularitySorter()
                    } label: {
                        Label("Ordenar por Likes (Popular)", systemImage: "hand.thumbsup.fill")
                    }
                    Divider()
                    Button("Todos (Recientes)") { controller.applyPixivPopularityTier(nil) }
                    Button("100+ guardados") { controller.applyPixivPopularityTier("100users入り") }
                    Button("500+ guardados") { controller.applyPixivPopularityTier("500users入り") }
                    Button("1000+ guardados") { controller.applyPixivPopularityTier("1000users入り") }
                    Button("5000+ guardados") { controller.applyPixivPopularityTier("5000users入り") }
                    Button("10000+ guardados") { controller.applyPixivPopularityTier("10000users入り") }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "flame.fill")
                        Text("Pop")
                    }
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.pink.opacity(0.22), in: Capsule())
                    .foregroundStyle(.pink)
                }
            } else if controller.site == .nhentai {
                Button {
                    quickJumpText = ""
                    showQuickJump = true
                } label: {
                    Text("#")
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.pink.opacity(0.22), in: Capsule())
                        .foregroundStyle(.pink)
                }
                .buttonStyle(.plain)
            }

            Button { controller.reload() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline.weight(.medium))
            }

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isFullscreen = true
                }
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.subheadline.weight(.medium))
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(white: 0.08))
    }
}
