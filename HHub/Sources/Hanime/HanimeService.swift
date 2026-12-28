import Foundation

@MainActor
final class HanimeService {
    static let shared = HanimeService()

    private let baseHeaders: [String: String] = [
        "Accept": "application/json",
        "X-Signature-Version": "web2"
    ]

    /// Tries Hanime's API routes via the ad-blocked same-origin WebView session,
    /// then falls back to extracting rendered video cards from `hanime.tv/search`.
    func search(query: String = "", sort: HanimeSort = .recent, page: Int = 0) async throws -> [HanimeHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var diagnostics: [String] = []

        // Strategy 1: Direct legacy search endpoint via URLSession (works if DNS resolves on user's ISP)
        if let hits = try? await tryLegacySearch(query: trimmed, sort: sort, page: page), !hits.isEmpty {
            return hits
        } else {
            diagnostics.append("search.htv-services.com no disponible")
        }

        // Strategy 2: Try hanime.tv/api/v11/search_hvs (2025/2026 endpoint)
        do {
            var headers = baseHeaders
            headers["X-Time"] = String(Int(Date().timeIntervalSince1970))
            let res = try await WebSessionClient.hanime.fetch(
                urlString: "https://hanime.tv/api/v11/search_hvs",
                headers: headers
            )
            if (200...299).contains(res.status), let data = res.body.data(using: .utf8) {
                let parsed = parseFlexibleVideoList(data: data)
                if !parsed.isEmpty {
                    return filterAndSort(parsed, query: trimmed, sort: sort)
                }
            } else {
                diagnostics.append("v11/search_hvs → HTTP \(res.status)")
            }
        } catch {
            diagnostics.append("v11/search_hvs → \(error.localizedDescription)")
        }

        // Strategy 3: Try hanime.tv/api/v8/landing via WebSessionClient
        do {
            var headers = baseHeaders
            headers["X-Time"] = String(Int(Date().timeIntervalSince1970))
            let res = try await WebSessionClient.hanime.fetch(
                urlString: "https://hanime.tv/api/v8/landing",
                headers: headers
            )
            if (200...299).contains(res.status),
               let data = res.body.data(using: .utf8),
               let landing = try? JSONDecoder().decode(HanimeLandingResponse.self, from: data) {
                var collected = landing.hentaiVideos ?? []
                for s in landing.sections ?? [] {
                    collected.append(contentsOf: s.hentaiVideos ?? [])
                }
                let unique = deduplicate(collected)
                if !unique.isEmpty {
                    return filterAndSort(unique, query: trimmed, sort: sort)
                }
            } else {
                diagnostics.append("v8/landing → HTTP \(res.status)")
            }
        } catch {
            diagnostics.append("v8/landing → \(error.localizedDescription)")
        }

        // Strategy 4: Load hanime.tv/search in hidden ad-blocked WKWebView and scrape rendered cards / NUXT state
        let searchPath: String
        if trimmed.isEmpty {
            searchPath = "https://hanime.tv/search"
        } else {
            let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            searchPath = "https://hanime.tv/search?q=\(encoded)"
        }

        if let searchURL = URL(string: searchPath) {
            let extractJS = """
            (() => {
                const items = [];
                const seen = new Set();

                // 1) Collect rendered /videos/hentai/ links
                document.querySelectorAll('a[href*="/videos/hentai/"]').forEach(a => {
                    const href = a.getAttribute('href') || '';
                    const match = href.match(/\\/videos\\/hentai\\/([^/?#]+)/);
                    if (!match) return;
                    const slug = match[1];
                    if (seen.has(slug)) return;
                    const img = a.querySelector('img');
                    const text = (a.innerText || img?.alt || '').trim().split('\\n')[0].trim();
                    const src = img ? (img.currentSrc || img.src || img.getAttribute('data-src') || '') : '';
                    seen.add(slug);
                    items.push({
                        name: text || slug.replace(/-/g, ' '),
                        slug: slug,
                        cover_url: src || null
                    });
                });

                // 2) Fallback: check inline __NUXT__ state if available
                try {
                    if (window.__NUXT__ && items.length === 0) {
                        const raw = JSON.stringify(window.__NUXT__);
                        const re = /"slug":"([a-z0-9-]+)"[^}]*?"name":"([^"]+)"/g;
                        let m;
                        while ((m = re.exec(raw)) !== null && items.length < 48) {
                            if (!seen.has(m[1])) {
                                seen.add(m[1]);
                                items.push({ name: m[2], slug: m[1], cover_url: null });
                            }
                        }
                    }
                } catch (_) {}

                return JSON.stringify({ title: document.title, count: items.length, items: items });
            })();
            """

            if let raw = try? await WebSessionClient.hanime.loadAndExtract(url: searchURL, waitSeconds: 3.0, js: extractJS) as? String,
               let data = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let arr = obj["items"] as? [[String: Any]],
               !arr.isEmpty {
                let hits = arr.compactMap { dict -> HanimeHit? in
                    guard let slug = dict["slug"] as? String, !slug.isEmpty else { return nil }
                    let name = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? slug
                    let cover = dict["cover_url"] as? String
                    return HanimeHit(
                        id: abs(slug.hashValue),
                        name: name.isEmpty ? slug : name,
                        slug: slug,
                        coverUrl: cover,
                        posterUrl: cover
                    )
                }
                if !hits.isEmpty {
                    return filterAndSort(deduplicate(hits), query: trimmed, sort: sort)
                }
            } else {
                diagnostics.append("DOM hanime.tv/search sin resultados")
            }
        }

        throw NSError(
            domain: "HanimeService",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "No se pudo cargar Hanime (\(diagnostics.joined(separator: " · "))). Toca 'Verificar / Login' si Cloudflare o Hanime piden sesión."]
        )
    }

    func fetchVideo(slug: String) async throws -> (synopsis: String?, streams: [HanimeStream], needsLogin: Bool) {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? slug
        var headers = baseHeaders
        headers["X-Time"] = String(Int(Date().timeIntervalSince1970))

        // 1) Try v8/video inside same-origin WebSessionClient
        if let res = try? await WebSessionClient.hanime.fetch(
            urlString: "https://hanime.tv/api/v8/video?id=\(encoded)",
            headers: headers
        ), (200...299).contains(res.status), let data = res.body.data(using: .utf8) {
            if let decoded = try? JSONDecoder().decode(HanimeVideoResponse.self, from: data) {
                let streams = (decoded.videosManifest?.servers.flatMap { $0.streams } ?? [])
                    .filter { $0.streamURL != nil }
                if !streams.isEmpty {
                    return (decoded.hentaiVideo?.description, streams, false)
                }
                // Hanime returned video metadata without streams (account login required since 2025/2026)
                return (decoded.hentaiVideo?.description, [], true)
            }
        }

        // 2) Try v11/handshake if available
        if let bodyData = try? JSONSerialization.data(withJSONObject: ["slug": slug]),
           let bodyStr = String(data: bodyData, encoding: .utf8) {
            var hsHeaders = headers
            hsHeaders["Content-Type"] = "application/json"
            if let res = try? await WebSessionClient.hanime.fetch(
                urlString: "https://hanime.tv/api/v11/handshake",
                method: "POST",
                headers: hsHeaders,
                body: bodyStr
            ), (200...299).contains(res.status), let data = res.body.data(using: .utf8) {
                if let m3u8URL = extractFirstM3U8(from: data) {
                    let stream = HanimeStream(
                        id: abs(m3u8URL.hashValue),
                        height: "Auto",
                        width: nil,
                        url: m3u8URL,
                        filesizeMbs: nil,
                        isGuestAllowed: true
                    )
                    return (nil, [stream], false)
                }
            }
        }

        // 3) Check rendered video page for <video>/<source> or embedded m3u8 URL
        if let videoURL = URL(string: "https://hanime.tv/videos/hentai/\(encoded)") {
            let js = """
            (() => {
                const found = [];
                document.querySelectorAll('video, source').forEach(el => {
                    if (el.src) found.push(el.src);
                });
                const html = document.documentElement.innerHTML;
                const re = /https?:\\/\\/[^"'\\s\\\\]+\\.m3u8[^"'\\s\\\\]*/g;
                let m;
                while ((m = re.exec(html)) !== null) {
                    found.push(m[0]);
                }
                const desc = document.querySelector('meta[name="description"]')?.content || '';
                return JSON.stringify({ urls: [...new Set(found)], desc });
            })();
            """
            if let raw = try? await WebSessionClient.hanime.loadAndExtract(url: videoURL, waitSeconds: 2.5, js: js) as? String,
               let data = raw.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let urls = (obj["urls"] as? [String]) ?? []
                let desc = obj["desc"] as? String
                let streams = urls.enumerated().map { idx, u in
                    HanimeStream(id: idx + 1, height: "Auto", width: nil, url: u, filesizeMbs: nil, isGuestAllowed: true)
                }
                return (desc, streams, streams.isEmpty)
            }
        }

        return (nil, [], true)
    }

    private func tryLegacySearch(query: String, sort: HanimeSort, page: Int) async throws -> [HanimeHit] {
        guard let url = URL(string: "https://search.htv-services.com/") else {
            throw NetworkError.invalidURL
        }
        let payload: [String: Any] = [
            "search_text": query,
            "tags": [],
            "tags_mode": "AND",
            "brands": [],
            "blacklist": [],
            "order_by": sort.rawValue,
            "ordering": "desc",
            "page": page
        ]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let headers = [
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Origin": "https://hanime.tv",
            "Referer": "https://hanime.tv/"
        ]
        let (data, _) = try await NetworkClient.shared.request(url: url, method: "POST", headers: headers, body: body)
        let wrapper = try JSONDecoder().decode(HanimeSearchResponse.self, from: data)
        guard let hitsData = wrapper.hits.data(using: .utf8) else { return [] }
        return try JSONDecoder().decode([HanimeHit].self, from: hitsData)
    }

    private func parseFlexibleVideoList(data: Data) -> [HanimeHit] {
        if let direct = try? JSONDecoder().decode([HanimeHit].self, from: data) {
            return deduplicate(direct)
        }
        if let landing = try? JSONDecoder().decode(HanimeLandingResponse.self, from: data) {
            var collected = landing.hentaiVideos ?? []
            for s in landing.sections ?? [] { collected.append(contentsOf: s.hentaiVideos ?? []) }
            return deduplicate(collected)
        }
        if let wrapper = try? JSONDecoder().decode(HanimeSearchResponse.self, from: data),
           let hitsData = wrapper.hits.data(using: .utf8),
           let hits = try? JSONDecoder().decode([HanimeHit].self, from: hitsData) {
            return deduplicate(hits)
        }
        return []
    }

    private func extractFirstM3U8(from data: Data) -> String? {
        guard let str = String(data: data, encoding: .utf8) else { return nil }
        guard let regex = try? NSRegularExpression(pattern: #"https?://[^"'\s\\]+\.m3u8[^"'\s\\]*"#) else { return nil }
        let range = NSRange(str.startIndex..., in: str)
        guard let match = regex.firstMatch(in: str, range: range),
              let swiftRange = Range(match.range, in: str) else { return nil }
        return String(str[swiftRange])
    }

    private func deduplicate(_ list: [HanimeHit]) -> [HanimeHit] {
        var seen = Set<String>()
        return list.filter { !$0.slug.isEmpty && seen.insert($0.slug).inserted }
    }

    private func filterAndSort(_ list: [HanimeHit], query: String, sort: HanimeSort) -> [HanimeHit] {
        var result = list
        if !query.isEmpty {
            let needle = query.lowercased()
            let filtered = result.filter {
                $0.name.lowercased().contains(needle)
                    || $0.slug.lowercased().contains(needle)
                    || ($0.brand?.lowercased().contains(needle) ?? false)
            }
            if !filtered.isEmpty { result = filtered }
        }
        switch sort {
        case .views:
            if result.contains(where: { $0.views != nil }) {
                result.sort { ($0.views ?? 0) > ($1.views ?? 0) }
            }
        case .likes:
            if result.contains(where: { $0.likes != nil }) {
                result.sort { ($0.likes ?? 0) > ($1.likes ?? 0) }
            }
        case .recent, .released:
            break
        }
        return result
    }
}
