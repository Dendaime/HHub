import Foundation

enum NHentaiSort: String, CaseIterable, Identifiable {
    case newest = "newest"
    case popularToday = "popular-today"
    case popularWeek = "popular-week"
    case popular = "popular"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .newest: return "Recientes"
        case .popularToday: return "Hoy"
        case .popularWeek: return "Semana"
        case .popular: return "Populares"
        }
    }

    var v1Value: String {
        switch self {
        case .newest: return ""
        case .popularToday: return "popular-today"
        case .popularWeek: return "popular-week"
        case .popular: return "popular"
        }
    }
}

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

struct NHentaiImageRef: Codable, Hashable {
    let t: String?
    let path: String?
    let w: Int?
    let h: Int?
}

struct NHentaiGallery: Codable, Identifiable, Hashable {
    let id: Int
    let mediaId: String
    let title: NHentaiTitle
    let cover: NHentaiImageRef?
    let thumbnail: NHentaiImageRef?
    let pages: [NHentaiImageRef]
    let numPages: Int?
    let numFavorites: Int?
    let uploadDate: Int?
    let tags: [NHentaiTag]

    enum CodingKeys: String, CodingKey {
        case id
        case mediaId = "media_id"
        case title
        case images
        case cover
        case thumbnail
        case pages
        case numPages = "num_pages"
        case numFavorites = "num_favorites"
        case uploadDate = "upload_date"
        case tags
    }

    private struct LegacyImages: Codable {
        let pages: [NHentaiImageRef]?
        let cover: NHentaiImageRef?
        let thumbnail: NHentaiImageRef?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        if let intId = try? c.decode(Int.self, forKey: .id) {
            self.id = intId
        } else if let strId = try? c.decode(String.self, forKey: .id), let intId = Int(strId) {
            self.id = intId
        } else {
            self.id = 0
        }

        if let mStr = try? c.decode(String.self, forKey: .mediaId) {
            self.mediaId = mStr
        } else if let mInt = try? c.decode(Int.self, forKey: .mediaId) {
            self.mediaId = String(mInt)
        } else {
            self.mediaId = ""
        }

        // Title can be object { english, japanese, pretty } or string in some responses
        if let titleObj = try? c.decode(NHentaiTitle.self, forKey: .title) {
            self.title = titleObj
        } else if let titleStr = try? c.decode(String.self, forKey: .title) {
            self.title = NHentaiTitle(english: titleStr, japanese: nil, pretty: titleStr)
        } else {
            self.title = NHentaiTitle(english: nil, japanese: nil, pretty: nil)
        }

        // Support both API v1 (`images: { cover, pages, thumbnail }`) and API v2 (`cover`, `pages`, `thumbnail` at root)
        let legacy = try? c.decode(LegacyImages.self, forKey: .images)
        self.cover = (try? c.decode(NHentaiImageRef.self, forKey: .cover)) ?? legacy?.cover
        self.thumbnail = (try? c.decode(NHentaiImageRef.self, forKey: .thumbnail)) ?? legacy?.thumbnail
        self.pages = (try? c.decode([NHentaiImageRef].self, forKey: .pages)) ?? legacy?.pages ?? []

        self.numPages = try? c.decode(Int.self, forKey: .numPages)
        self.numFavorites = try? c.decode(Int.self, forKey: .numFavorites)
        self.uploadDate = try? c.decode(Int.self, forKey: .uploadDate)
        self.tags = (try? c.decode([NHentaiTag].self, forKey: .tags)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(mediaId, forKey: .mediaId)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(cover, forKey: .cover)
        try c.encodeIfPresent(thumbnail, forKey: .thumbnail)
        try c.encode(pages, forKey: .pages)
        try c.encodeIfPresent(numPages, forKey: .numPages)
        try c.encodeIfPresent(numFavorites, forKey: .numFavorites)
        try c.encodeIfPresent(uploadDate, forKey: .uploadDate)
        try c.encode(tags, forKey: .tags)
    }

    var displayTitle: String {
        let candidates = [title.pretty, title.english, title.japanese]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty }) ?? "Gallery #\(id)"
    }

    var fullTitle: String {
        let candidates = [title.english, title.pretty, title.japanese]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty }) ?? "Gallery #\(id)"
    }

    var totalPages: Int {
        if let numPages, numPages > 0 { return numPages }
        return pages.count
    }

    var languageBadge: String? {
        let langs = tags.filter { $0.type == "language" && $0.name != "translated" && $0.name != "rewrite" }
        guard let name = langs.first?.name.lowercased() else { return nil }
        switch name {
        case "english": return "EN"
        case "japanese": return "JP"
        case "chinese": return "CN"
        case "spanish": return "ES"
        case "korean": return "KR"
        case "french": return "FR"
        case "russian": return "RU"
        default: return name.prefix(2).uppercased()
        }
    }

    var coverURL: URL? {
        if let path = thumbnail?.path ?? cover?.path, !path.isEmpty {
            return Self.thumbURL(fromPath: path)
        }
        guard !mediaId.isEmpty else { return nil }
        let ext = Self.fileExtension(for: cover?.t ?? thumbnail?.t ?? "j")
        return URL(string: "https://t3.nhentai.net/galleries/\(mediaId)/cover.\(ext)")
    }

    var pageURLs: [URL] {
        pages.enumerated().compactMap { idx, page in
            if let path = page.path, !path.isEmpty {
                return Self.fullURL(fromPath: path)
            }
            guard !mediaId.isEmpty else { return nil }
            let ext = Self.fileExtension(for: page.t ?? "j")
            return URL(string: "https://i3.nhentai.net/galleries/\(mediaId)/\(idx + 1).\(ext)")
        }
    }

    var pageThumbURLs: [URL] {
        pages.enumerated().compactMap { idx, page in
            if let path = page.path, !path.isEmpty {
                return Self.thumbURL(fromPath: path)
            }
            guard !mediaId.isEmpty else { return nil }
            let ext = Self.fileExtension(for: page.t ?? "j")
            return URL(string: "https://t3.nhentai.net/galleries/\(mediaId)/\(idx + 1)t.\(ext)")
        }
    }

    var groupedTags: [(type: String, label: String, tags: [NHentaiTag])] {
        let order: [(String, String)] = [
            ("parody", "Parodias"),
            ("character", "Personajes"),
            ("tag", "Tags"),
            ("artist", "Artistas"),
            ("group", "Grupos"),
            ("language", "Idiomas"),
            ("category", "Categorías")
        ]
        var dict: [String: [NHentaiTag]] = [:]
        for tag in tags {
            dict[tag.type.lowercased(), default: []].append(tag)
        }
        return order.compactMap { key, label in
            guard let list = dict[key], !list.isEmpty else { return nil }
            return (key, label, list.sorted { ($0.count ?? 0) > ($1.count ?? 0) })
        }
    }

    private static func thumbURL(fromPath path: String) -> URL? {
        if path.hasPrefix("http") { return URL(string: path) }
        let clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "https://t3.nhentai.net/\(clean)")
    }

    private static func fullURL(fromPath path: String) -> URL? {
        if path.hasPrefix("http") { return URL(string: path) }
        let clean = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return URL(string: "https://i3.nhentai.net/\(clean)")
    }

    static func fileExtension(for code: String) -> String {
        switch code {
        case "p", "png": return "png"
        case "g", "gif": return "gif"
        case "w", "webp": return "webp"
        default: return "jpg"
        }
    }
}

struct NHentaiTitle: Codable, Hashable {
    let english: String?
    let japanese: String?
    let pretty: String?
}

struct NHentaiTag: Codable, Identifiable, Hashable {
    let id: Int
    let type: String
    let name: String
    let count: Int?
}
