import Foundation

final class HanimeService {
    static let shared = HanimeService()

    func search(query: String = "", page: Int = 0) async throws -> [HanimeHit] {
        guard let url = URL(string: "https://search.htv-services.com/") else {
            throw NetworkError.invalidURL
        }

        let payload: [String: Any] = [
            "search_text": query,
            "tags": [],
            "tags_mode": "AND",
            "brands": [],
            "blacklist": [],
            "order_by": "created_at_unix",
            "ordering": "desc",
            "page": page
        ]

        let body = try JSONSerialization.data(withJSONObject: payload)
        let headers: [String: String] = [
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Origin": "https://hanime.tv",
            "Referer": "https://hanime.tv/"
        ]

        let (data, _) = try await NetworkClient.shared.request(
            url: url,
            method: "POST",
            headers: headers,
            body: body
        )

        let wrapper = try JSONDecoder().decode(HanimeSearchResponse.self, from: data)
        guard let hitsData = wrapper.hits.data(using: .utf8) else {
            return []
        }
        return try JSONDecoder().decode([HanimeHit].self, from: hitsData)
    }

    func fetchVideo(slug: String) async throws -> HanimeVideoResponse {
        let encoded = slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? slug
        guard let url = URL(string: "https://hanime.tv/api/v8/video?id=\(encoded)") else {
            throw NetworkError.invalidURL
        }

        let headers: [String: String] = [
            "Accept": "application/json",
            "Referer": "https://hanime.tv/videos/hentai/\(slug)",
            "X-Signature-Version": "web2",
            "X-Time": String(Int(Date().timeIntervalSince1970))
        ]

        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        return try JSONDecoder().decode(HanimeVideoResponse.self, from: data)
    }
}
