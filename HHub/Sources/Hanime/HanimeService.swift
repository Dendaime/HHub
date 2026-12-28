import Foundation

final class HanimeService {
    static let shared = HanimeService()

    private let baseHeaders: [String: String] = [
        "Accept": "application/json",
        "Origin": "https://hanime.tv",
        "Referer": "https://hanime.tv/",
        "X-Signature-Version": "web2"
    ]

    func fetchTrending(page: Int = 0) async throws -> [HanimeHit] {
        guard let url = URL(string: "https://hanime.tv/api/v8/browse-trending?time=month&page=\(page)&order_by=views&ordering=desc") else {
            throw NetworkError.invalidURL
        }
        var headers = baseHeaders
        headers["X-Time"] = String(Int(Date().timeIntervalSince1970))

        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        do {
            let response = try JSONDecoder().decode(HanimeTrendingResponse.self, from: data)
            return response.hentaiVideos
        } catch {
            throw NetworkError.decodingError(error)
        }
    }

    func search(query: String = "", page: Int = 0) async throws -> [HanimeHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await fetchTrending(page: page)
        }

        // Try search.htv-services.com first; if DNS/host fails, fallback to filtering trending
        if let url = URL(string: "https://search.htv-services.com/") {
            let payload: [String: Any] = [
                "search_text": trimmed,
                "tags": [],
                "tags_mode": "AND",
                "brands": [],
                "blacklist": [],
                "order_by": "created_at_unix",
                "ordering": "desc",
                "page": page
            ]
            if let body = try? JSONSerialization.data(withJSONObject: payload) {
                var headers = baseHeaders
                headers["Content-Type"] = "application/json"
                if let (data, _) = try? await NetworkClient.shared.request(
                    url: url,
                    method: "POST",
                    headers: headers,
                    body: body
                ),
                let wrapper = try? JSONDecoder().decode(HanimeSearchResponse.self, from: data),
                let hitsData = wrapper.hits.data(using: .utf8),
                let hits = try? JSONDecoder().decode([HanimeHit].self, from: hitsData) {
                    return hits
                }
            }
        }

        let all = try await fetchTrending(page: page)
        let needle = trimmed.lowercased()
        return all.filter { $0.name.lowercased().contains(needle) || ($0.brand?.lowercased().contains(needle) ?? false) }
    }

    func fetchVideo(slug: String) async throws -> HanimeVideoResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? slug
        guard let url = URL(string: "https://hanime.tv/api/v8/video?id=\(encoded)") else {
            throw NetworkError.invalidURL
        }

        var headers = baseHeaders
        headers["Referer"] = "https://hanime.tv/videos/hentai/\(slug)"
        headers["X-Time"] = String(Int(Date().timeIntervalSince1970))

        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        return try JSONDecoder().decode(HanimeVideoResponse.self, from: data)
    }
}
