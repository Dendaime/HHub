import Foundation

struct PixivSessionInfo {
    let isLoggedIn: Bool
    let userId: String?
    let csrfToken: String?
    let isPremium: Bool
}

@MainActor
final class PixivService {
    static let shared = PixivService()

    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    static let imageHeaders: [String: String] = [
        "Referer": "https://www.pixiv.net/",
        "User-Agent": desktopUA
    ]

    private(set) var sessionInfo = PixivSessionInfo(isLoggedIn: false, userId: nil, csrfToken: nil, isPremium: false)

    /// Reads the live Pixiv session (`csrfToken`, `userId`, `isPremium`) from the persistent WKWebView context.
    func refreshSession() async -> PixivSessionInfo {
        let cookies = await WebSessionClient.pixiv.cookies(for: "pixiv.net")
        let hasSession = cookies.contains { $0.name == "PHPSESSID" && !$0.value.isEmpty }

        if !hasSession {
            sessionInfo = PixivSessionInfo(isLoggedIn: false, userId: nil, csrfToken: nil, isPremium: false)
            return sessionInfo
        }

        let js = """
        (() => {
            let token = null;
            let userId = null;
            let isPremium = false;

            const meta = document.querySelector('meta[name="global-data"]');
            if (meta && meta.content) {
                try {
                    const gd = JSON.parse(meta.content);
                    token = gd.token || token;
                    if (gd.userData) {
                        userId = gd.userData.id ? String(gd.userData.id) : userId;
                        isPremium = Boolean(gd.userData.premium);
                    }
                } catch (_) {}
            }

            if (!token) {
                const csrfMeta = document.querySelector('meta[name="csrf-token"]');
                if (csrfMeta) token = csrfMeta.content;
            }
            if (!token && window.pixiv && window.pixiv.context) {
                token = window.pixiv.context.token || null;
            }

            return JSON.stringify({ token, userId, isPremium });
        })();
        """

        if let raw = try? await WebSessionClient.pixiv.evaluateJS(js) as? String,
           let data = raw.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let token = obj["token"] as? String
            var userId = obj["userId"] as? String
            let isPremium = (obj["isPremium"] as? Bool) ?? false

            // Fallback userId from PHPSESSID prefix (`12345678_abcdef...`)
            if userId == nil || userId?.isEmpty == true,
               let phpSess = cookies.first(where: { $0.name == "PHPSESSID" })?.value {
                let parts = phpSess.split(separator: "_")
                if let first = parts.first, Int(first) != nil {
                    userId = String(first)
                }
            }

            sessionInfo = PixivSessionInfo(
                isLoggedIn: true,
                userId: userId,
                csrfToken: token,
                isPremium: isPremium
            )
            return sessionInfo
        }

        // Fallback if JS didn't find meta yet
        var fallbackUserId: String?
        if let phpSess = cookies.first(where: { $0.name == "PHPSESSID" })?.value,
           let first = phpSess.split(separator: "_").first, Int(first) != nil {
            fallbackUserId = String(first)
        }
        sessionInfo = PixivSessionInfo(isLoggedIn: true, userId: fallbackUserId, csrfToken: nil, isPremium: false)
        return sessionInfo
    }

    /// Tag search matching pixiv.net behavior:
    /// - Chronological (`date_d`) by default with NO hidden filters.
    /// - Popularity sort (`popular_d`): uses native popular order when Premium, or Pixiv's free
    ///   `popular` preview + `users入り` tiers when not Premium so it works inside ANY tag (e.g. `pokemon`).
    func search(
        query: String,
        order: PixivSortOrder = .newest,
        popularityTier: PixivPopularityTier = .any,
        mode: PixivContentMode = .all,
        page: Int = 1
    ) async throws -> [PixivIllustItem] {
        let baseQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)

        // Default feed when search bar is empty: latest artworks on pixiv.net
        if baseQuery.isEmpty && popularityTier == .any {
            if order == .newest {
                return try await fetchTopOrLatest(mode: mode, page: page)
            }
            // Popular without tag -> popular illustration search
            return try await executeSearch(word: "1000users入り", order: "date_d", mode: mode, page: page)
        }

        var terms: [String] = []
        if !baseQuery.isEmpty { terms.append(baseQuery) }
        if let suffix = popularityTier.tagSuffix { terms.append(suffix) }
        let fullQuery = terms.joined(separator: " ")

        if order == .popular && !baseQuery.isEmpty && popularityTier == .any {
            // 1) Try native popular_d if Premium
            if sessionInfo.isPremium {
                let items = try await executeSearch(word: fullQuery, order: "popular_d", mode: mode, page: page)
                if !items.isEmpty { return items }
            }

            // 2) Free popularity inside the tag: combine Pixiv's free popular preview (page 1)
            //    with high-bookmark `users入り` tiers so results are genuinely popular artworks for that tag.
            var collected: [PixivIllustItem] = []
            if page == 1, let preview = try? await executePopularPreview(word: baseQuery, mode: mode) {
                collected.append(contentsOf: preview)
            }
            let tierWord = "\(baseQuery) 1000users入り"
            if let highTier = try? await executeSearch(word: tierWord, order: "date_d", mode: mode, page: page) {
                collected.append(contentsOf: highTier)
            }
            if collected.isEmpty {
                let midTier = "\(baseQuery) 500users入り"
                if let fallback = try? await executeSearch(word: midTier, order: "date_d", mode: mode, page: page) {
                    collected.append(contentsOf: fallback)
                }
            }
            if collected.isEmpty {
                collected = try await executeSearch(word: fullQuery, order: "date_d", mode: mode, page: page)
            }
            var seen = Set<Int>()
            return collected.filter { seen.insert($0.illustId).inserted }
        }

        return try await executeSearch(word: fullQuery, order: "date_d", mode: mode, page: page)
    }

    private func fetchTopOrLatest(mode: PixivContentMode, page: Int) async throws -> [PixivIllustItem] {
        // Use search for "イラスト" or "オリジナル" ordered newest first so pagination works cleanly
        let word = mode == .r18 ? "R-18" : "オリジナル"
        return try await executeSearch(word: word, order: "date_d", mode: mode, page: page)
    }

    private func executeSearch(word: String, order: String, mode: PixivContentMode, page: Int) async throws -> [PixivIllustItem] {
        let encodedPath = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word
        let encodedWord = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let urlString = "https://www.pixiv.net/ajax/search/illustrations/\(encodedPath)?word=\(encodedWord)&order=\(order)&mode=\(mode.rawValue)&p=\(page)&s_mode=s_tag"

        let res = try await WebSessionClient.pixiv.fetch(
            urlString: urlString,
            headers: ["Accept": "application/json"]
        )
        guard (200...299).contains(res.status), let data = res.body.data(using: .utf8) else {
            throw NetworkError.httpError(res.status)
        }
        do {
            let decoded = try JSONDecoder().decode(PixivSearchResponse.self, from: data)
            let items = decoded.body?.illust?.data ?? decoded.body?.illustManga?.data ?? []
            return items.filter { $0.illustId > 0 }
        } catch {
            throw NetworkError.decodingError(error)
        }
    }

    private func executePopularPreview(word: String, mode: PixivContentMode) async throws -> [PixivIllustItem] {
        let encodedPath = word.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? word
        let encodedWord = word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word
        let urlString = "https://www.pixiv.net/ajax/search/artworks/\(encodedPath)?word=\(encodedWord)&order=date_d&mode=\(mode.rawValue)&p=1&s_mode=s_tag"

        let res = try await WebSessionClient.pixiv.fetch(
            urlString: urlString,
            headers: ["Accept": "application/json"]
        )
        guard (200...299).contains(res.status), let data = res.body.data(using: .utf8) else {
            return []
        }
        guard let decoded = try? JSONDecoder().decode(PixivSearchResponse.self, from: data) else {
            return []
        }
        let rec = decoded.body?.popular?.recent ?? []
        let perm = decoded.body?.popular?.permanent ?? []
        return (rec + perm).filter { $0.illustId > 0 }
    }

    func fetchIllustDetail(illustId: Int) async throws -> PixivIllustDetail? {
        let res = try await WebSessionClient.pixiv.fetch(
            urlString: "https://www.pixiv.net/ajax/illust/\(illustId)",
            headers: ["Accept": "application/json"]
        )
        guard (200...299).contains(res.status), let data = res.body.data(using: .utf8) else {
            throw NetworkError.httpError(res.status)
        }
        let decoded = try JSONDecoder().decode(PixivIllustDetailResponse.self, from: data)
        return decoded.body
    }

    func fetchIllustPages(illustId: Int) async throws -> [URL] {
        let res = try await WebSessionClient.pixiv.fetch(
            urlString: "https://www.pixiv.net/ajax/illust/\(illustId)/pages",
            headers: ["Accept": "application/json"]
        )
        guard (200...299).contains(res.status), let data = res.body.data(using: .utf8) else {
            throw NetworkError.httpError(res.status)
        }
        let response = try JSONDecoder().decode(PixivIllustPagesResponse.self, from: data)
        let pages = response.body ?? []
        return pages.compactMap { page in
            let str = page.urls.regular ?? page.urls.original ?? page.urls.small ?? ""
            return URL(string: str)
        }
    }

    // MARK: - Like & Bookmark (Authenticated)

    func likeIllust(illustId: Int) async throws {
        var info = sessionInfo
        if info.csrfToken == nil {
            info = await refreshSession()
        }
        guard info.isLoggedIn, let token = info.csrfToken else {
            throw NetworkError.unauthorized
        }

        let payload = try JSONSerialization.data(withJSONObject: ["illust_id": String(illustId)])
        let bodyStr = String(data: payload, encoding: .utf8) ?? "{}"

        let res = try await WebSessionClient.pixiv.fetch(
            urlString: "https://www.pixiv.net/ajax/illusts/like",
            method: "POST",
            headers: [
                "Content-Type": "application/json; charset=utf-8",
                "Accept": "application/json",
                "x-csrf-token": token
            ],
            body: bodyStr
        )
        guard (200...299).contains(res.status) else {
            if res.status == 401 || res.status == 403 {
                throw NetworkError.unauthorized
            }
            throw NetworkError.httpError(res.status)
        }
    }

    /// Returns the created bookmark ID string on success.
    func addBookmark(illustId: Int, isPrivate: Bool = false) async throws -> String? {
        var info = sessionInfo
        if info.csrfToken == nil {
            info = await refreshSession()
        }
        guard info.isLoggedIn, let token = info.csrfToken else {
            throw NetworkError.unauthorized
        }

        let jsonObj: [String: Any] = [
            "illust_id": String(illustId),
            "restrict": isPrivate ? 1 : 0,
            "comment": "",
            "tags": []
        ]
        let payload = try JSONSerialization.data(withJSONObject: jsonObj)
        let bodyStr = String(data: payload, encoding: .utf8) ?? "{}"

        let res = try await WebSessionClient.pixiv.fetch(
            urlString: "https://www.pixiv.net/ajax/illusts/bookmarks/add",
            method: "POST",
            headers: [
                "Content-Type": "application/json; charset=utf-8",
                "Accept": "application/json",
                "x-csrf-token": token
            ],
            body: bodyStr
        )
        guard (200...299).contains(res.status) else {
            if res.status == 401 || res.status == 403 {
                throw NetworkError.unauthorized
            }
            throw NetworkError.httpError(res.status)
        }
        if let data = res.body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let body = obj["body"] as? [String: Any],
           let bId = body["last_bookmark_id"] {
            return String(describing: bId)
        }
        return nil
    }

    func removeBookmark(bookmarkId: String) async throws {
        var info = sessionInfo
        if info.csrfToken == nil {
            info = await refreshSession()
        }
        guard info.isLoggedIn, let token = info.csrfToken else {
            throw NetworkError.unauthorized
        }

        let encoded = bookmarkId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bookmarkId
        let res = try await WebSessionClient.pixiv.fetch(
            urlString: "https://www.pixiv.net/ajax/illusts/bookmarks/delete",
            method: "POST",
            headers: [
                "Content-Type": "application/x-www-form-urlencoded; charset=utf-8",
                "Accept": "application/json",
                "x-csrf-token": token
            ],
            body: "bookmark_id=\(encoded)"
        )
        guard (200...299).contains(res.status) else {
            if res.status == 401 || res.status == 403 {
                throw NetworkError.unauthorized
            }
            throw NetworkError.httpError(res.status)
        }
    }

    func fetchMyBookmarks(offset: Int = 0, limit: Int = 48, isPrivate: Bool = false) async throws -> [PixivIllustItem] {
        var info = sessionInfo
        if info.userId == nil {
            info = await refreshSession()
        }
        guard info.isLoggedIn, let userId = info.userId else {
            throw NetworkError.unauthorized
        }

        let rest = isPrivate ? "hide" : "show"
        let urlString = "https://www.pixiv.net/ajax/user/\(userId)/illusts/bookmarks?tag=&offset=\(offset)&limit=\(limit)&rest=\(rest)"
        let res = try await WebSessionClient.pixiv.fetch(
            urlString: urlString,
            headers: ["Accept": "application/json"]
        )
        guard (200...299).contains(res.status), let data = res.body.data(using: .utf8) else {
            throw NetworkError.httpError(res.status)
        }
        let decoded = try JSONDecoder().decode(PixivBookmarksResponse.self, from: data)
        return (decoded.body?.works ?? []).filter { $0.illustId > 0 }
    }
}
