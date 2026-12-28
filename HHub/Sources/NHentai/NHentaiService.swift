import Foundation

final class NHentaiService {
    static let shared = NHentaiService()

    private let baseURL = "https://nhentai.net"
    private let headers: [String: String] = [
        "Referer": "https://nhentai.net/",
        "Accept": "application/json"
    ]

    func fetchLatest(page: Int = 1) async throws -> NHentaiListResponse {
        guard let url = URL(string: "\(baseURL)/api/galleries/all?page=\(page)") else {
            throw NetworkError.invalidURL
        }
        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        do {
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        } catch {
            throw NetworkError.decodingError(error)
        }
    }

    func search(query: String, page: Int = 1) async throws -> NHentaiListResponse {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        guard let url = URL(string: "\(baseURL)/api/galleries/search?query=\(encoded)&page=\(page)") else {
            throw NetworkError.invalidURL
        }
        let (data, _) = try await NetworkClient.shared.request(url: url, headers: headers)
        do {
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        } catch {
            throw NetworkError.decodingError(error)
        }
    }
}
