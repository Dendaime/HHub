import Foundation

final class PixivService {
    static let shared = PixivService()

    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    static let imageHeaders: [String: String] = [
        "Referer": "https://www.pixiv.net/",
        "User-Agent": desktopUA
    ]

    private let apiHeaders: [String: String] = [
        "Referer": "https://www.pixiv.net/ranking.php",
        "User-Agent": desktopUA,
        "Accept": "application/json, text/javascript, */*; q=0.01",
        "X-Requested-With": "XMLHttpRequest",
        "Accept-Language": "en-US,en;q=0.9"
    ]

    func fetchRanking(mode: String = "daily", page: Int = 1) async throws -> [PixivRankingItem] {
        guard let url = URL(string: "https://www.pixiv.net/ranking.php?mode=\(mode)&p=\(page)&format=json") else {
            throw NetworkError.invalidURL
        }
        let (data, _) = try await NetworkClient.shared.request(url: url, headers: apiHeaders)
        do {
            let response = try JSONDecoder().decode(PixivPublicRankingResponse.self, from: data)
            return response.contents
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
