import Foundation

enum PixivSortOrder: String, CaseIterable, Identifiable {
    case newest = "date_d"
    case popular = "popular_d"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .newest: return "Recientes"
        case .popular: return "Populares"
        }
    }
}

enum PixivContentMode: String, CaseIterable, Identifiable {
    case all = "all"
    case safe = "safe"
    case r18 = "r18"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "Todo"
        case .safe: return "SFW"
        case .r18: return "R-18"
        }
    }
}

enum PixivPopularityTier: String, CaseIterable, Identifiable {
    case any = "Todos"
    case p100 = "100+"
    case p500 = "500+"
    case p1000 = "1000+"
    case p5000 = "5000+"
    case p10000 = "10000+"

    var id: String { rawValue }

    var tagSuffix: String? {
        switch self {
        case .any: return nil
        case .p100: return "100users入り"
        case .p500: return "500users入り"
        case .p1000: return "1000users入り"
        case .p5000: return "5000users入り"
        case .p10000: return "10000users入り"
        }
    }
}

struct PixivSearchResponse: Codable {
    let error: Bool?
    let body: PixivSearchBody?
}

struct PixivSearchBody: Codable {
    let illust: PixivSearchIllustContainer?
    let illustManga: PixivSearchIllustContainer?
    let popular: PixivPopularContainer?
}

struct PixivPopularContainer: Codable {
    let recent: [PixivIllustItem]?
    let permanent: [PixivIllustItem]?
}

struct PixivSearchIllustContainer: Codable {
    let data: [PixivIllustItem]
    let total: Int?
}

struct PixivBookmarksResponse: Codable {
    let error: Bool?
    let body: PixivBookmarksBody?
}

struct PixivBookmarksBody: Codable {
    let works: [PixivIllustItem]?
    let total: Int?
}

struct PixivIllustItem: Codable, Identifiable, Hashable {
    let illustId: Int
    let title: String
    let userId: String
    let userName: String
    let url: String
    let pageCount: Int
    let tags: [String]
    let bookmarkData: PixivBookmarkRef?
    let bookmarkCount: Int?

    var id: Int { illustId }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case userId
        case userName
        case url
        case pageCount
        case tags
        case bookmarkData
        case bookmarkCount
    }

    init(
        illustId: Int,
        title: String,
        userId: String = "",
        userName: String,
        url: String,
        pageCount: Int = 1,
        tags: [String] = [],
        bookmarkData: PixivBookmarkRef? = nil,
        bookmarkCount: Int? = nil
    ) {
        self.illustId = illustId
        self.title = title
        self.userId = userId
        self.userName = userName
        self.url = url
        self.pageCount = pageCount
        self.tags = tags
        self.bookmarkData = bookmarkData
        self.bookmarkCount = bookmarkCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let intId = try? c.decode(Int.self, forKey: .id) {
            self.illustId = intId
        } else if let strId = try? c.decode(String.self, forKey: .id), let intId = Int(strId) {
            self.illustId = intId
        } else {
            self.illustId = 0
        }
        self.title = (try? c.decode(String.self, forKey: .title)) ?? "Sin título"
        if let uStr = try? c.decode(String.self, forKey: .userId) {
            self.userId = uStr
        } else if let uInt = try? c.decode(Int.self, forKey: .userId) {
            self.userId = String(uInt)
        } else {
            self.userId = ""
        }
        self.userName = (try? c.decode(String.self, forKey: .userName)) ?? "Artista"
        self.url = (try? c.decode(String.self, forKey: .url)) ?? ""
        if let countInt = try? c.decode(Int.self, forKey: .pageCount) {
            self.pageCount = countInt
        } else if let countStr = try? c.decode(String.self, forKey: .pageCount), let countInt = Int(countStr) {
            self.pageCount = countInt
        } else {
            self.pageCount = 1
        }
        self.tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        self.bookmarkData = try? c.decode(PixivBookmarkRef.self, forKey: .bookmarkData)
        self.bookmarkCount = try? c.decode(Int.self, forKey: .bookmarkCount)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(String(illustId), forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(userId, forKey: .userId)
        try c.encode(userName, forKey: .userName)
        try c.encode(url, forKey: .url)
        try c.encode(pageCount, forKey: .pageCount)
        try c.encode(tags, forKey: .tags)
        try c.encodeIfPresent(bookmarkData, forKey: .bookmarkData)
        try c.encodeIfPresent(bookmarkCount, forKey: .bookmarkCount)
    }

    var imageURL: URL? {
        guard !url.isEmpty else { return nil }
        return URL(string: url)
    }
}

struct PixivBookmarkRef: Codable, Hashable {
    let id: String
    let `private`: Bool?
}

struct PixivIllustDetailResponse: Codable {
    let error: Bool?
    let body: PixivIllustDetail?
}

struct PixivIllustDetail: Codable {
    let id: String?
    let title: String?
    let description: String?
    let userId: String?
    let userName: String?
    let likeCount: Int?
    let bookmarkCount: Int?
    let viewCount: Int?
    let likeData: Bool?
    let bookmarkData: PixivBookmarkRef?
    let pageCount: Int?
    let tags: PixivDetailTags?

    var tagNames: [String] {
        tags?.tags?.map { $0.tag } ?? []
    }
}

struct PixivDetailTags: Codable {
    let tags: [PixivTagEntry]?
}

struct PixivTagEntry: Codable, Hashable {
    let tag: String
}

struct PixivIllustPagesResponse: Codable {
    let error: Bool?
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
