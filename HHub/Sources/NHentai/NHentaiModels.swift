import Foundation

struct NHentaiListResponse: Codable {
    let result: [NHentaiGallery]
    let numPages: Int?
    let perPage: Int?

    enum CodingKeys: String, CodingKey {
        case result
        case numPages = "num_pages"
        case perPage = "per_page"
    }
}

struct NHentaiGallery: Codable, Identifiable, Hashable {
    let id: Int
    let mediaId: String
    let title: NHentaiTitle
    let images: NHentaiImages
    let numPages: Int?
    let numFavorites: Int?
    let tags: [NHentaiTag]?

    enum CodingKeys: String, CodingKey {
        case id
        case mediaId = "media_id"
        case title
        case images
        case numPages = "num_pages"
        case numFavorites = "num_favorites"
        case tags
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let intId = try? container.decode(Int.self, forKey: .id) {
            self.id = intId
        } else if let strId = try? container.decode(String.self, forKey: .id), let intId = Int(strId) {
            self.id = intId
        } else {
            self.id = 0
        }
        self.mediaId = try container.decode(String.self, forKey: .mediaId)
        self.title = try container.decode(NHentaiTitle.self, forKey: .title)
        self.images = try container.decode(NHentaiImages.self, forKey: .images)
        self.numPages = try? container.decode(Int.self, forKey: .numPages)
        self.numFavorites = try? container.decode(Int.self, forKey: .numFavorites)
        self.tags = try? container.decode([NHentaiTag].self, forKey: .tags)
    }

    var displayTitle: String {
        title.pretty ?? title.english ?? title.japanese ?? "Gallery #\(id)"
    }

    var coverURL: URL? {
        let ext = Self.fileExtension(for: images.cover.t)
        return URL(string: "https://t3.nhentai.net/galleries/\(mediaId)/cover.\(ext)")
    }

    var pageURLs: [URL] {
        images.pages.enumerated().compactMap { idx, page in
            let ext = Self.fileExtension(for: page.t)
            return URL(string: "https://i3.nhentai.net/galleries/\(mediaId)/\(idx + 1).\(ext)")
        }
    }

    static func fileExtension(for code: String) -> String {
        switch code {
        case "p": return "png"
        case "g": return "gif"
        case "w": return "webp"
        default: return "jpg"
        }
    }
}

struct NHentaiTitle: Codable, Hashable {
    let english: String?
    let japanese: String?
    let pretty: String?
}

struct NHentaiImages: Codable, Hashable {
    let pages: [NHentaiImageInfo]
    let cover: NHentaiImageInfo
    let thumbnail: NHentaiImageInfo?
}

struct NHentaiImageInfo: Codable, Hashable {
    let t: String
    let w: Int?
    let h: Int?
}

struct NHentaiTag: Codable, Identifiable, Hashable {
    let id: Int
    let type: String
    let name: String
    let count: Int?
}
