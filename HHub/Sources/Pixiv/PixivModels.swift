import Foundation

struct PixivPublicRankingResponse: Codable {
    let contents: [PixivRankingItem]
}

struct PixivRankingItem: Codable, Identifiable, Hashable {
    let illustId: Int
    let title: String
    let userName: String
    let url: String
    let illustPageCount: String?
    let tags: [String]?

    var id: Int { illustId }

    enum CodingKeys: String, CodingKey {
        case illustId = "illust_id"
        case title
        case userName = "user_name"
        case url
        case illustPageCount = "illust_page_count"
        case tags
    }

    var imageURL: URL? {
        URL(string: url)
    }

    var pageCount: Int {
        Int(illustPageCount ?? "1") ?? 1
    }
}

struct PixivIllustPagesResponse: Codable {
    let error: Bool
    let body: [PixivIllustPage]?
}

struct PixivIllustPage: Codable, Hashable {
    let urls: PixivPageURLs
}

struct PixivPageURLs: Codable, Hashable {
    let regular: String?
    let original: String?
    let small: String?
}
