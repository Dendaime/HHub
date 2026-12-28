import Foundation

final class HanimeService {
    static let shared = HanimeService()

    private let baseHeaders: [String: String] = [
        "Accept": "application/json",
        "Origin": "https://hanime.tv",
        "Referer": "https://hanime.tv/",
        "X-Signature-Version": "web2"
    ]

    func fetchLanding() async throws -> [HanimeHit] {
        guard let url = URL(string: "https://hanime.tv/api/v8/landing") else {
            throw NetworkError.invalidURL
        }
        var headers = baseHeaders
        headers["X-Time"] = String(Int(Date().timeIntervalSince1970))

        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        do {
            let response = try JSONDecoder().decode(HanimeLandingResponse.self, from: data)
            var collected: [HanimeHit] = []
            if let direct = response.hentaiVideos {
                collected.append(contentsOf: direct)
            }
            if let sections = response.sections {
                for section in sections {
                    if let vids = section.hentaiVideos {
                        collected.append(contentsOf: vids)
                    }
                }
            }
            // Deduplicate preserving order
            var seen = Set<Int>()
            return collected.filter { seen.insert($0.id).inserted }
        } catch {
            throw NetworkError.decodingError(error)
        }
    }

    func search(query: String = "", page: Int = 0) async throws -> [HanimeHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return try await fetchLanding()
        }

        // Try search.htv-services.com first; if unreachable, filter landing results locally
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

        let all = try await fetchLanding()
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
