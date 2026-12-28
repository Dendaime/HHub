import Foundation

struct PixivSearchResponse: Codable {
    let error: Bool?
    let body: PixivSearchBody?
}

struct PixivSearchBody: Codable {
    let illust: PixivSearchIllustContainer?
    let illustManga: PixivSearchIllustContainer?
}

struct PixivSearchIllustContainer: Codable {
    let data: [PixivIllustItem]
}

struct PixivIllustItem: Codable, Identifiable, Hashable {
    let illustId: Int
    let title: String
    let userName: String
    let url: String
    let pageCount: Int
    let tags: [String]

    var id: Int { illustId }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case userName
        case url
        case pageCount
        case tags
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
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(String(illustId), forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(userName, forKey: .userName)
        try c.encode(url, forKey: .url)
        try c.encode(pageCount, forKey: .pageCount)
        try c.encode(tags, forKey: .tags)
    }

    var imageURL: URL? {
        URL(string: url)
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
