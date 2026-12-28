import SwiftUI
import UIKit

final class ImageMemoryCache {
    static let shared = ImageMemoryCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 250
        cache.totalCostLimit = 120 * 1024 * 1024
    }

    func image(for key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: UIImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

struct RemoteImageView: View {
    let url: URL?
    var headers: [String: String] = [:]
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var isLoading = false
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            } else {
                ZStack {
                    Color.secondary.opacity(0.12)
                    if isLoading {
                        ProgressView()
                    }
                }
            }
        }
        .task(id: url) {
            await load()
        }
    }

    @MainActor
    private func load() async {
        guard let url else {
            failed = true
            return
        }

        let key = url.absoluteString
        if let cached = ImageMemoryCache.shared.image(for: key) {
            self.image = cached
            self.failed = false
            return
        }

        isLoading = true
        failed = false
        defer { isLoading = false }

        do {
            var req = URLRequest(url: url)
            req.setValue(NetworkClient.shared.userAgent, forHTTPHeaderField: "User-Agent")
            for (k, v) in headers {
                req.setValue(v, forHTTPHeaderField: k)
            }
            let (data, response) = try await NetworkClient.shared.session.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let uiImage = UIImage(data: data) else {
                failed = true
                return
            }
            ImageMemoryCache.shared.setImage(uiImage, for: key)
            self.image = uiImage
        } catch {
            if !Task.isCancelled {
                failed = true
            }
        }
    }
}
