import SwiftUI
import WebKit
import UIKit

enum PixivPopMetric: String, CaseIterable, Identifiable {
    case likes = "likes"
    case bookmarks = "bookmarks"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .likes: return "Likes"
        case .bookmarks: return "Guardados"
        }
    }

    var systemImage: String {
        switch self {
        case .likes: return "hand.thumbsup.fill"
        case .bookmarks: return "heart.fill"
        }
    }
}

enum PixivAgeFilter: String, CaseIterable, Identifiable {
    case all = "all"
    case safe = "safe"
    case r18 = "r18"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Todo"
        case .safe: return "All ages"
        case .r18: return "R-18"
        }
    }
}

struct PixivTagContext {
    let rawTag: String
    let subtype: String // "illustrations", "manga", or "artworks"
    let mode: PixivAgeFilter
    let searchMode: String // "s_tag", "s_tag_full", "s_tc"

    static let tierSuffixes = ["10000users入り", "5000users入り", "1000users入り", "500users入り", "100users入り"]

    static func parse(from urlString: String) -> PixivTagContext? {
        guard let url = URL(string: urlString),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let path = url.path
        guard let regex = try? NSRegularExpression(pattern: #"/tags/([^/]+)(?:/(illustrations|manga|artworks))?"#),
              let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
              let tagRange = Range(match.range(at: 1), in: path) else {
            return nil
        }

        let encodedTag = String(path[tagRange])
        var decodedTag = encodedTag.removingPercentEncoding ?? encodedTag
        for tier in tierSuffixes {
            decodedTag = decodedTag.replacingOccurrences(of: tier, with: "")
        }
        decodedTag = decodedTag
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !decodedTag.isEmpty else { return nil }

        let subtype: String
        if match.range(at: 2).location != NSNotFound,
           let subRange = Range(match.range(at: 2), in: path) {
            subtype = String(path[subRange])
        } else {
            subtype = "artworks"
        }

        let queryItems = components.queryItems ?? []
        let modeRaw = queryItems.first(where: { $0.name == "mode" })?.value ?? "all"
        let mode = PixivAgeFilter(rawValue: modeRaw) ?? .all
        let sMode = queryItems.first(where: { $0.name == "s_mode" })?.value ?? "s_tag"

        return PixivTagContext(rawTag: decodedTag, subtype: subtype, mode: mode, searchMode: sMode)
    }

    var ajaxSegment: String {
        switch subtype {
        case "illustrations": return "illustrations"
        case "manga": return "manga"
        default: return "artworks"
        }
    }

    func tagURL(withTier tier: String?) -> URL? {
        let finalTag = tier.map { "\(rawTag) \($0)" } ?? rawTag
        guard let encoded = finalTag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }
        var comps = URLComponents(string: "https://www.pixiv.net/en/tags/\(encoded)/\(subtype)")
        var items: [URLQueryItem] = []
        if mode != .all {
            items.append(URLQueryItem(name: "mode", value: mode.rawValue))
        }
        if searchMode != "s_tag" {
            items.append(URLQueryItem(name: "s_mode", value: searchMode))
        }
        comps?.queryItems = items.isEmpty ? nil : items
        return comps?.url
    }
}

struct PixivRankedArtwork: Identifiable, Hashable {
    let id: String
    let title: String
    let userName: String
    let thumbURL: String
    let pageCount: Int
    let xRestrict: Int // 0 = all ages, 1 = R-18, 2 = R-18G
    let likeCount: Int
    let bookmarkCount: Int
    let isBookmarked: Bool

    var artworkURL: URL? {
        URL(string: "https://www.pixiv.net/en/artworks/\(id)")
    }

    static func formatCount(_ value: Int) -> String {
        if value >= 1000 {
            let k = Double(value) / 1000.0
            return k >= 10 ? String(format: "%.0fk", k) : String(format: "%.1fk", k)
        }
        return "\(value)"
    }
}

@MainActor
final class PixivPopularityViewModel: ObservableObject {
    @Published var items: [PixivRankedArtwork] = []
    @Published var metric: PixivPopMetric = .likes
    @Published var ageFilter: PixivAgeFilter = .all
    @Published var activeTag: String = ""
    @Published var subtypeLabel: String = "Artworks"
    @Published var isLoading = false
    @Published var statusText = ""
    @Published var errorMessage: String?
    @Published var progress: Double = 0
    @Published var currentLimit = 48

    private var statsCache: [String: (likes: Int, bookmarks: Int, isBookmarked: Bool, xRestrict: Int, pageCount: Int)] = [:]
    private weak var webView: WKWebView?
    private var context: PixivTagContext?
    private var isCancelled = false

    func configure(webView: WKWebView, initialContext: PixivTagContext) {
        self.webView = webView
        self.context = initialContext
        self.activeTag = initialContext.rawTag
        self.ageFilter = initialContext.mode
        switch initialContext.subtype {
        case "illustrations": self.subtypeLabel = "Illustrations"
        case "manga": self.subtypeLabel = "Manga"
        default: self.subtypeLabel = "Artworks"
        }
    }

    func cancel() {
        isCancelled = true
    }

    var sortedItems: [PixivRankedArtwork] {
        items.sorted { a, b in
            switch metric {
            case .likes:
                if a.likeCount != b.likeCount { return a.likeCount > b.likeCount }
                return a.bookmarkCount > b.bookmarkCount
            case .bookmarks:
                if a.bookmarkCount != b.bookmarkCount { return a.bookmarkCount > b.bookmarkCount }
                return a.likeCount > b.likeCount
            }
        }
    }

    func loadMore() async {
        currentLimit = min(120, currentLimit + 36)
        await fetchAndRank()
    }

    func fetchAndRank() async {
        guard let webView, let ctx = context else {
            errorMessage = "Abre primero un tag en Pixiv (ej. #pokemon)."
            return
        }

        isCancelled = false
        isLoading = true
        errorMessage = nil
        progress = 0.08
        statusText = "Buscando publicaciones populares de #\(ctx.rawTag)..."

        do {
            // Step 1: Collect candidate artworks from Pixiv's free popular preview + users入り tiers + recent pages
            let candidates = try await fetchCandidates(webView: webView, ctx: ctx, mode: ageFilter, maxCount: currentLimit)
            guard !isCancelled else { return }

            if candidates.isEmpty {
                isLoading = false
                items = []
                errorMessage = "No se encontraron publicaciones para #\(ctx.rawTag) con este filtro."
                return
            }

            // Step 2: Fetch real likeCount & bookmarkCount for each candidate in polite batches of 6
            let total = candidates.count
            var resolved: [PixivRankedArtwork] = []
            resolved.reserveCapacity(total)

            let batchSize = 6
            var idx = 0
            while idx < total {
                guard !isCancelled else { return }
                let end = min(idx + batchSize, total)
                let slice = Array(candidates[idx..<end])

                // Separate already-cached vs uncached IDs
                var toFetch: [String] = []
                for c in slice where statsCache[c.id] == nil {
                    toFetch.append(c.id)
                }

                if !toFetch.isEmpty {
                    let fetched = try await fetchStatsBatch(webView: webView, ids: toFetch)
                    for (id, stat) in fetched {
                        statsCache[id] = stat
                    }
                }

                for c in slice {
                    let cached = statsCache[c.id]
                    let art = PixivRankedArtwork(
                        id: c.id,
                        title: c.title,
                        userName: c.userName,
                        thumbURL: c.thumbURL,
                        pageCount: cached?.pageCount ?? c.pageCount,
                        xRestrict: cached?.xRestrict ?? c.xRestrict,
                        likeCount: cached?.likes ?? 0,
                        bookmarkCount: cached?.bookmarks ?? 0,
                        isBookmarked: cached?.isBookmarked ?? c.isBookmarked
                    )
                    resolved.append(art)
                }

                idx = end
                items = resolved
                progress = 0.15 + (0.85 * Double(idx) / Double(total))
                statusText = "Ordenando \(idx) / \(total) por \(metric.label.lowercased())..."
            }

            progress = 1.0
            statusText = "\(resolved.count) obras ordenadas por \(metric.label.lowercased())"
        } catch {
            if !isCancelled {
                errorMessage = "Error al obtener estadísticas: \(error.localizedDescription)"
            }
        }

        isLoading = false
    }

    private struct Candidate {
        let id: String
        let title: String
        let userName: String
        let thumbURL: String
        let pageCount: Int
        let xRestrict: Int
        let isBookmarked: Bool
    }

    private func fetchCandidates(
        webView: WKWebView,
        ctx: PixivTagContext,
        mode: PixivAgeFilter,
        maxCount: Int
    ) async throws -> [Candidate] {
        let js = """
        return await (async () => {
            const tag = tagArg;
            const seg = segArg;
            const mode = modeArg;
            const sMode = sModeArg;
            const maxCount = maxCountArg;

            const seen = new Set();
            const out = [];

            function pushList(arr) {
                if (!Array.isArray(arr)) return;
                for (const it of arr) {
                    if (!it || !it.id) continue;
                    const id = String(it.id);
                    if (seen.has(id)) continue;
                    if (!it.url) continue;
                    seen.add(id);
                    out.push({
                        id,
                        title: it.title || '',
                        userName: it.userName || '',
                        thumbURL: it.url || '',
                        pageCount: Number(it.pageCount || 1),
                        xRestrict: Number(it.xRestrict || 0),
                        isBookmarked: Boolean(it.bookmarkData)
                    });
                }
            }

            async function getJSON(url) {
                try {
                    const r = await fetch(url, { credentials: 'include', headers: { 'Accept': 'application/json' } });
                    if (!r.ok) return null;
                    return await r.json();
                } catch (_) {
                    return null;
                }
            }

            function buildSearchURL(query, page) {
                const enc = encodeURIComponent(query);
                return `/ajax/search/${seg}/${enc}?word=${enc}&order=date_d&mode=${mode}&p=${page}&s_mode=${sMode}`;
            }

            // 1) Pixiv's free popular preview (permanent + recent top picks)
            const encTag = encodeURIComponent(tag);
            const previewJSON = await getJSON(`/ajax/search/artworks/${encTag}?word=${encTag}&order=date_d&mode=${mode}&p=1&s_mode=${sMode}`);
            if (previewJSON && previewJSON.body && previewJSON.body.popular) {
                pushList(previewJSON.body.popular.permanent);
                pushList(previewJSON.body.popular.recent);
            }

            // 2) High-bookmark community tiers (exact same tag, highest popularity first)
            const tiers = ['10000users入り', '5000users入り', '1000users入り', '500users入り'];
            const tierResults = await Promise.all(tiers.map(t => getJSON(buildSearchURL(`${tag} ${t}`, 1))));
            for (const json of tierResults) {
                if (!json || !json.body) continue;
                const bucket = json.body.illust || json.body.manga || json.body.illustManga;
                if (bucket && bucket.data) pushList(bucket.data);
                if (out.length >= maxCount) break;
            }

            // 3) Fallback / deeper fill for niche tags with few users入り works
            if (out.length < Math.min(24, maxCount)) {
                const recentPages = await Promise.all([
                    getJSON(buildSearchURL(tag, 1)),
                    getJSON(buildSearchURL(tag, 2))
                ]);
                for (const json of recentPages) {
                    if (!json || !json.body) continue;
                    const bucket = json.body.illust || json.body.manga || json.body.illustManga;
                    if (bucket && bucket.data) pushList(bucket.data);
                }
            }

            return JSON.stringify(out.slice(0, maxCount));
        })();
        """

        let args: [String: Any] = [
            "tagArg": ctx.rawTag,
            "segArg": ctx.ajaxSegment,
            "modeArg": mode.rawValue,
            "sModeArg": ctx.searchMode,
            "maxCountArg": maxCount
        ]

        let raw = try await webView.callAsyncJavaScript(js, arguments: args, in: nil, contentWorld: .page)
        guard let jsonStr = raw as? String,
              let data = jsonStr.data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return []
        }

        return arr.compactMap { d in
            guard let id = d["id"] as? String, let thumb = d["thumbURL"] as? String else { return nil }
            return Candidate(
                id: id,
                title: d["title"] as? String ?? "",
                userName: d["userName"] as? String ?? "",
                thumbURL: thumb,
                pageCount: d["pageCount"] as? Int ?? 1,
                xRestrict: d["xRestrict"] as? Int ?? 0,
                isBookmarked: d["isBookmarked"] as? Bool ?? false
            )
        }
    }

    private func fetchStatsBatch(
        webView: WKWebView,
        ids: [String]
    ) async throws -> [String: (likes: Int, bookmarks: Int, isBookmarked: Bool, xRestrict: Int, pageCount: Int)] {
        let js = """
        return await (async () => {
            const results = {};
            await Promise.all(idsArg.map(async (id) => {
                try {
                    const r = await fetch(`/ajax/illust/${id}`, { credentials: 'include', headers: { 'Accept': 'application/json' } });
                    if (!r.ok) return;
                    const j = await r.json();
                    const b = j && j.body;
                    if (!b) return;
                    results[id] = {
                        likes: Number(b.likeCount || 0),
                        bookmarks: Number(b.bookmarkCount || 0),
                        isBookmarked: Boolean(b.bookmarkData),
                        xRestrict: Number(b.xRestrict || 0),
                        pageCount: Number(b.pageCount || 1)
                    };
                } catch (_) {}
            }));
            return JSON.stringify(results);
        })();
        """

        let raw = try await webView.callAsyncJavaScript(js, arguments: ["idsArg": ids], in: nil, contentWorld: .page)
        guard let jsonStr = raw as? String,
              let data = jsonStr.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            return [:]
        }

        var map: [String: (Int, Int, Bool, Int, Int)] = [:]
        for (id, info) in dict {
            map[id] = (
                info["likes"] as? Int ?? 0,
                info["bookmarks"] as? Int ?? 0,
                info["isBookmarked"] as? Bool ?? false,
                info["xRestrict"] as? Int ?? 0,
                info["pageCount"] as? Int ?? 1
            )
        }
        return map
    }
}

private final class PixivThumbCache {
    static let shared = PixivThumbCache()
    private let cache = NSCache<NSString, UIImage>()
    private init() {
        cache.countLimit = 200
        cache.totalCostLimit = 80 * 1024 * 1024
    }
    func image(for key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func set(_ img: UIImage, for key: String) { cache.setObject(img, forKey: key as NSString) }
}

private struct PixivThumbView: View {
    let urlString: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Color(white: 0.14)
            }
        }
        .task(id: urlString) {
            if let cached = PixivThumbCache.shared.image(for: urlString) {
                self.image = cached
                return
            }
            guard let url = URL(string: urlString) else { return }
            var req = URLRequest(url: url)
            req.setValue("https://www.pixiv.net/", forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200...299).contains(http.statusCode),
               let ui = UIImage(data: data) {
                PixivThumbCache.shared.set(ui, for: urlString)
                self.image = ui
            }
        }
    }
}

struct PixivPopularitySheet: View {
    let webView: WKWebView
    let context: PixivTagContext
    let onSelectArtwork: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = PixivPopularityViewModel()

    private let columns = [
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3),
        GridItem(.flexible(), spacing: 3)
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Metric toggle (Likes vs Guardados) + Age filter matching Pixiv mobile
                HStack(spacing: 8) {
                    Picker("Ordenar", selection: $vm.metric) {
                        ForEach(PixivPopMetric.allCases) { m in
                            Text(m.label).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)

                    Menu {
                        ForEach(PixivAgeFilter.allCases) { mode in
                            Button {
                                vm.ageFilter = mode
                                Task { await vm.fetchAndRank() }
                            } label: {
                                if vm.ageFilter == mode {
                                    Label(mode.label, systemImage: "checkmark")
                                } else {
                                    Text(mode.label)
                                }
                            }
                        }
                    } label: {
                        Text(vm.ageFilter.label)
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(vm.ageFilter == .r18 ? Color.red.opacity(0.25) : Color(white: 0.2), in: Capsule())
                            .foregroundStyle(vm.ageFilter == .r18 ? .red : .white)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if vm.isLoading {
                    VStack(spacing: 4) {
                        ProgressView(value: vm.progress)
                            .tint(.pink)
                        Text(vm.statusText)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                }

                if let error = vm.errorMessage, vm.items.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundStyle(.pink)
                        Text(error)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        Button("Reintentar") {
                            Task { await vm.fetchAndRank() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.pink)
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 3) {
                            ForEach(vm.sortedItems) { art in
                                Button {
                                    if let url = art.artworkURL {
                                        onSelectArtwork(url)
                                        dismiss()
                                    }
                                } label: {
                                    ZStack {
                                        PixivThumbView(urlString: art.thumbURL)
                                            .aspectRatio(1, contentMode: .fill)
                                            .clipped()

                                        // Top badges (R-18 / R-18G + page count) matching Pixiv mobile
                                        VStack {
                                            HStack(spacing: 3) {
                                                if art.xRestrict == 1 {
                                                    Text("R-18")
                                                        .font(.system(size: 9, weight: .heavy))
                                                        .padding(.horizontal, 4)
                                                        .padding(.vertical, 2)
                                                        .background(Color.red, in: RoundedRectangle(cornerRadius: 3))
                                                        .foregroundStyle(.white)
                                                } else if art.xRestrict == 2 {
                                                    Text("R-18G")
                                                        .font(.system(size: 9, weight: .heavy))
                                                        .padding(.horizontal, 4)
                                                        .padding(.vertical, 2)
                                                        .background(Color.red, in: RoundedRectangle(cornerRadius: 3))
                                                        .foregroundStyle(.white)
                                                }
                                                Spacer()
                                                if art.pageCount > 1 {
                                                    HStack(spacing: 2) {
                                                        Image(systemName: "square.on.square.fill")
                                                            .font(.system(size: 8))
                                                        Text("\(art.pageCount)")
                                                            .font(.system(size: 9, weight: .bold))
                                                    }
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 2)
                                                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 3))
                                                    .foregroundStyle(.white)
                                                }
                                            }
                                            .padding(4)

                                            Spacer()

                                            // Bottom real stat pill + bookmark indicator
                                            HStack {
                                                HStack(spacing: 3) {
                                                    Image(systemName: vm.metric.systemImage)
                                                        .font(.system(size: 9))
                                                    Text(PixivRankedArtwork.formatCount(vm.metric == .likes ? art.likeCount : art.bookmarkCount))
                                                        .font(.system(size: 10, weight: .bold).monospacedDigit())
                                                }
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 2)
                                                .background(.black.opacity(0.68), in: Capsule())
                                                .foregroundStyle(.white)

                                                Spacer()

                                                if art.isBookmarked {
                                                    Image(systemName: "heart.fill")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(.pink)
                                                        .shadow(radius: 2)
                                                }
                                            }
                                            .padding(4)
                                        }
                                    }
                                    .aspectRatio(1, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 2))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !vm.items.isEmpty && !vm.isLoading && vm.currentLimit < 120 {
                            Button {
                                Task { await vm.loadMore() }
                            } label: {
                                Label("Analizar más publicaciones", systemImage: "plus.circle")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                            .tint(.pink)
                            .padding()
                        }
                    }
                    .background(Color.black)
                }
            }
            .background(Color.black)
            .navigationTitle("#\(vm.activeTag) · \(vm.subtypeLabel)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") {
                        vm.cancel()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await vm.fetchAndRank() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(vm.isLoading)
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            vm.configure(webView: webView, initialContext: context)
            await vm.fetchAndRank()
        }
        .onDisappear {
            vm.cancel()
        }
    }
}
