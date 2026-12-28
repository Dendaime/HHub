import Foundation

enum HanimeSort: String, CaseIterable, Identifiable {
    case recent = "created_at_unix"
    case views = "views"
    case likes = "likes"
    case released = "released_at_unix"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recent: return "Recientes"
        case .views: return "Más vistos"
        case .likes: return "Más likes"
        case .released: return "Estrenos"
        }
    }
}

struct HanimeLandingResponse: Codable {
    let sections: [HanimeLandingSection]?
    let hentaiVideos: [HanimeHit]?

    enum CodingKeys: String, CodingKey {
        case sections
        case hentaiVideos = "hentai_videos"
    }
}

struct HanimeLandingSection: Codable {
    let title: String?
    let hentaiVideos: [HanimeHit]?

    enum CodingKeys: String, CodingKey {
        case title
        case hentaiVideos = "hentai_videos"
    }
}

struct HanimeSearchResponse: Codable {
    let hits: String
    let nbPages: Int?
    let page: Int?
}

struct HanimeHit: Codable, Identifiable, Hashable {
    let id: Int
    let name: String
    let slug: String
    let coverUrl: String?
    let posterUrl: String?
    let views: Int?
    let likes: Int?
    let brand: String?
    let tags: [String]?

    enum CodingKeys: String, CodingKey {
        case id, name, slug, views, likes, brand, tags
        case coverUrl = "cover_url"
        case posterUrl = "poster_url"
    }

    init(
        id: Int,
        name: String,
        slug: String,
        coverUrl: String? = nil,
        posterUrl: String? = nil,
        views: Int? = nil,
        likes: Int? = nil,
        brand: String? = nil,
        tags: [String]? = nil
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.coverUrl = coverUrl
        self.posterUrl = posterUrl
        self.views = views
        self.likes = likes
        self.brand = brand
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let intId = try? c.decode(Int.self, forKey: .id) {
            self.id = intId
        } else if let strId = try? c.decode(String.self, forKey: .id), let intId = Int(strId) {
            self.id = intId
        } else {
            self.id = abs((try? c.decode(String.self, forKey: .slug))?.hashValue ?? 0)
        }
        self.name = (try? c.decode(String.self, forKey: .name)) ?? "Video"
        self.slug = (try? c.decode(String.self, forKey: .slug)) ?? ""
        self.coverUrl = try? c.decode(String.self, forKey: .coverUrl)
        self.posterUrl = try? c.decode(String.self, forKey: .posterUrl)
        self.views = try? c.decode(Int.self, forKey: .views)
        self.likes = try? c.decode(Int.self, forKey: .likes)
        self.brand = try? c.decode(String.self, forKey: .brand)
        self.tags = try? c.decode([String].self, forKey: .tags)
    }

    var thumbnailURL: URL? {
        let raw = coverUrl ?? posterUrl ?? ""
        guard !raw.isEmpty else { return nil }
        return URL(string: raw)
    }
}

struct HanimeVideoResponse: Codable {
    let hentaiVideo: HanimeVideoInfo?
    let videosManifest: HanimeManifest?

    enum CodingKeys: String, CodingKey {
        case hentaiVideo = "hentai_video"
        case videosManifest = "videos_manifest"
    }
}

struct HanimeVideoInfo: Codable {
    let id: Int?
    let name: String?
    let slug: String?
    let description: String?
    let coverUrl: String?
    let posterUrl: String?
    let likes: Int?
    let views: Int?

    enum CodingKeys: String, CodingKey {
        case id, name, slug, description, likes, views
        case coverUrl = "cover_url"
        case posterUrl = "poster_url"
    }
}

struct HanimeManifest: Codable {
    let servers: [HanimeServer]
}

struct HanimeServer: Codable {
    let id: Int?
    let name: String?
    let streams: [HanimeStream]
}

struct HanimeStream: Codable, Identifiable, Hashable {
    let id: Int
    let height: String
    let width: Int?
    let url: String
    let filesizeMbs: Int?
    let isGuestAllowed: Bool?

    enum CodingKeys: String, CodingKey {
        case id, height, width, url
        case filesizeMbs = "filesize_mbs"
        case isGuestAllowed = "is_guest_allowed"
    }

    var streamURL: URL? {
        guard !url.isEmpty else { return nil }
        return URL(string: url)
    }
}
