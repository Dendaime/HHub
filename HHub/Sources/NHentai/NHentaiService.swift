import Foundation

@MainActor
final class NHentaiService {
    static let shared = NHentaiService()

    private let baseURL = "https://nhentai.net"
    private let headers: [String: String] = [
        "Accept": "application/json"
    ]

    private func fetchJSONData(path: String) async throws -> Data {
        let fullURL = "\(baseURL)\(path)"
        let result = try await WebSessionClient.nhentai.fetch(urlString: fullURL, headers: headers)

        let lower = result.body.prefix(1000).lowercased()
        let isCF = (result.status == 403 || result.status == 503)
            && (lower.contains("cloudflare") || lower.contains("just a moment") || lower.contains("cf-chl"))
        if isCF || (result.body.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") && lower.contains("just a moment")) {
            throw NetworkError.cloudflareBlocked
        }

        if result.status == 403 && lower.contains("age") {
            throw NetworkError.cloudflareBlocked
        }

        guard (200...299).contains(result.status) else {
            throw NetworkError.httpError(result.status)
        }

        guard let data = result.body.data(using: .utf8) else {
            throw NetworkError.httpError(-1)
        }
        return data
    }

    func fetchLatest(page: Int = 1, sort: NHentaiSort = .newest) async throws -> NHentaiListResponse {
        if sort != .newest {
            return try await search(query: "", page: page, sort: sort)
        }
        // Try API v2 first, fallback to legacy v1
        do {
            let data = try await fetchJSONData(path: "/api/v2/galleries?page=\(page)")
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        } catch NetworkError.cloudflareBlocked {
            throw NetworkError.cloudflareBlocked
        } catch {
            let data = try await fetchJSONData(path: "/api/galleries/all?page=\(page)")
            do {
                return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
            } catch {
                throw NetworkError.decodingError(error)
            }
        }
    }

    func search(query: String, page: Int = 1, sort: NHentaiSort = .newest) async throws -> NHentaiListResponse {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let q = trimmed.isEmpty ? "*" : trimmed
        let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q

        do {
            let path = "/api/v2/search?query=\(encoded)&sort=\(sort.rawValue)&page=\(page)"
            let data = try await fetchJSONData(path: path)
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        } catch NetworkError.cloudflareBlocked {
            throw NetworkError.cloudflareBlocked
        } catch {
            let sortParam = sort.v1Value.isEmpty ? "" : "&sort=\(sort.v1Value)"
            let path = "/api/galleries/search?query=\(encoded)&page=\(page)\(sortParam)"
            let data = try await fetchJSONData(path: path)
            do {
                return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
            } catch {
                throw NetworkError.decodingError(error)
            }
        }
    }

    func fetchGallery(id: Int) async throws -> NHentaiGallery {
        do {
            let data = try await fetchJSONData(path: "/api/v2/galleries/\(id)")
            return try JSONDecoder().decode(NHentaiGallery.self, from: data)
        } catch NetworkError.cloudflareBlocked {
            throw NetworkError.cloudflareBlocked
        } catch {
            let data = try await fetchJSONData(path: "/api/gallery/\(id)")
            do {
                return try JSONDecoder().decode(NHentaiGallery.self, from: data)
            } catch {
                throw NetworkError.decodingError(error)
            }
        }
    }

    func fetchByTag(tagId: Int, page: Int = 1) async throws -> NHentaiListResponse {
        do {
            let data = try await fetchJSONData(path: "/api/v2/galleries/tagged?tag_id=\(tagId)&page=\(page)")
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        } catch NetworkError.cloudflareBlocked {
            throw NetworkError.cloudflareBlocked
        } catch {
            let data = try await fetchJSONData(path: "/api/galleries/tagged?tag_id=\(tagId)&page=\(page)")
            return try JSONDecoder().decode(NHentaiListResponse.self, from: data)
        }
    }

    func fetchRelated(galleryId: Int) async -> [NHentaiGallery] {
        let paths = [
            "/api/v2/galleries/\(galleryId)/related",
            "/api/gallery/\(galleryId)/related"
        ]
        for path in paths {
            if let data = try? await fetchJSONData(path: path),
               let resp = try? JSONDecoder().decode(NHentaiListResponse.self, from: data) {
                return resp.result
            }
        }
        return []
    }
}
