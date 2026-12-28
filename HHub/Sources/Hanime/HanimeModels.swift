import Foundation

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
    let brand: String?
    let tags: [String]?

    enum CodingKeys: String, CodingKey {
        case id, name, slug, views, brand, tags
        case coverUrl = "cover_url"
        case posterUrl = "poster_url"
    }

    var thumbnailURL: URL? {
        URL(string: coverUrl ?? posterUrl ?? "")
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
    let id: Int
    let name: String
    let slug: String
    let description: String?
    let coverUrl: String?
    let posterUrl: String?

    enum CodingKeys: String, CodingKey {
        case id, name, slug, description
        case coverUrl = "cover_url"
        case posterUrl = "poster_url"
    }
}

struct HanimeManifest: Codable {
    let servers: [HanimeServer]
}

struct HanimeServer: Codable {
    let id: Int
    let name: String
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
