import Foundation

enum NetworkError: LocalizedError {
    case invalidURL
    case cloudflareBlocked
    case unauthorized
    case httpError(Int)
    case decodingError(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL inválida."
        case .cloudflareBlocked:
            return "Cloudflare requiere verificación. Toca para resolver el desafío."
        case .unauthorized:
            return "Sesión expirada o no autenticado."
        case .httpError(let code):
            return "Error HTTP \(code)."
        case .decodingError(let error):
            return "Error procesando datos: \(error.localizedDescription)"
        }
    }
}

final class NetworkClient {
    static let shared = NetworkClient()

    let session: URLSession
    var userAgent: String {
        get {
            UserDefaults.standard.string(forKey: "hhub_user_agent")
                ?? "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "hhub_user_agent")
        }
    }

    private init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpCookieAcceptPolicy = .always
        config.httpShouldSetCookies = true
        config.timeoutIntervalForRequest = 25
        config.urlCache = URLCache(
            memoryCapacity: 50 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            diskPath: "hhub_url_cache"
        )
        self.session = URLSession(configuration: config)
    }

    func request(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        for (key, value) in headers {
            req.setValue(value, forHTTPHeaderField: key)
        }

        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw NetworkError.httpError(-1)
        }

        if http.statusCode == 403 || http.statusCode == 503 {
            let serverHeader = http.value(forHTTPHeaderField: "Server")?.lowercased() ?? ""
            let bodyPreview = String(data: data.prefix(512), encoding: .utf8)?.lowercased() ?? ""
            if serverHeader.contains("cloudflare") || bodyPreview.contains("cloudflare") || bodyPreview.contains("just a moment") {
                throw NetworkError.cloudflareBlocked
            }
        }

        if http.statusCode == 401 {
            throw NetworkError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            throw NetworkError.httpError(http.statusCode)
        }

        return (data, http)
    }
}
