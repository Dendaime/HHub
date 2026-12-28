import Foundation

enum PixivPopularityFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case p100 = "100+"
    case p500 = "500+"
    case p1000 = "1000+"
    case p5000 = "5000+"
    case p10000 = "10000+"

    var id: String { rawValue }

    /// Free Pixiv popularity filter using the community bookmark-threshold tag trick.
    var tagSuffix: String? {
        switch self {
        case .all: return nil
        case .p100: return "100users入り"
        case .p500: return "500users入り"
        case .p1000: return "1000users入り"
        case .p5000: return "5000users入り"
        case .p10000: return "10000users入り"
        }
    }
}

final class PixivService {
    static let shared = PixivService()

    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    static let imageHeaders: [String: String] = [
        "Referer": "https://www.pixiv.net/",
        "User-Agent": desktopUA
    ]

    private let apiHeaders: [String: String] = [
        "Referer": "https://www.pixiv.net/",
        "User-Agent": desktopUA,
        "Accept": "application/json, text/javascript, */*; q=0.01",
        "X-Requested-With": "XMLHttpRequest",
        "Accept-Language": "en-US,en;q=0.9"
    ]

    func search(
        query: String,
        popularity: PixivPopularityFilter = .p1000,
        page: Int = 1
    ) async throws -> [PixivIllustItem] {
        let baseQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var terms: [String] = []
        if !baseQuery.isEmpty {
            terms.append(baseQuery)
        }
        if let suffix = popularity.tagSuffix {
            terms.append(suffix)
        }
        if terms.isEmpty {
            terms.append("1000users入り")
        }

        let fullQuery = terms.joined(separator: " ")
        let encoded = fullQuery.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fullQuery
        let wordParam = fullQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? fullQuery

        guard let url = URL(string: "https://www.pixiv.net/ajax/search/illustrations/\(encoded)?word=\(wordParam)&order=date_d&mode=all&p=\(page)&s_mode=s_tag") else {
            throw NetworkError.invalidURL
        }

        let (data, _) = try await NetworkClient.shared.request(url: url, headers: apiHeaders)
        do {
            let response = try JSONDecoder().decode(PixivSearchResponse.self, from: data)
            let items = response.body?.illust?.data ?? response.body?.illustManga?.data ?? []
            return items
        } catch {
            throw NetworkError.decodingError(error)
        }
    }

    func fetchIllustPages(illustId: Int) async throws -> [URL] {
        guard let url = URL(string: "https://www.pixiv.net/ajax/illust/\(illustId)/pages") else {
            throw NetworkError.invalidURL
        }
        let (data, _) = try await NetworkClient.shared.request(url: url, headers: apiHeaders)
        let response = try JSONDecoder().decode(PixivIllustPagesResponse.self, from: data)
        let pages = response.body ?? []
        return pages.compactMap { page in
            let str = page.urls.regular ?? page.urls.original ?? page.urls.small ?? ""
            return URL(string: str)
        }
    }
}
