import Foundation

// MARK: - Server configuration

/// Persisted connection settings for the self-hosted Books server.
struct ServerConfig: Codable, Equatable {
    var baseURL: String
    var token: String
    var expiresAt: Int64
    var username: String

    static let empty = ServerConfig(baseURL: "", token: "", expiresAt: 0, username: "")

    var isLoggedIn: Bool {
        !baseURL.isEmpty && !token.isEmpty && (expiresAt == 0 || expiresAt * 1000 > Int64(Date().timeIntervalSince1970 * 1000))
    }

    /// Normalized base URL without a trailing slash, or nil when unusable.
    var normalizedBaseURL: URL? {
        var text = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.lowercased().hasPrefix("http://"), !text.lowercased().hasPrefix("https://") {
            text = "http://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard let url = URL(string: text), url.host != nil else { return nil }
        return url
    }
}

// MARK: - Library models

/// A book as returned by `GET /api/library/books`.
struct LibraryBook: Codable, Identifiable, Equatable {
    let key: String
    var name: String
    var author: String
    var description: String
    var md5: String
    var cover: String
    var format: String
    var publisher: String
    var size: Int64
    var page: Int
    var path: String
    var charset: String
    var isbn: String?
    var doubanId: String?
    var tags: String?
    var series: String?
    var publishedAt: String?
    var source: String?
    var sourceUrl: String?
    var rating: String?
    var visibleToAll: Bool?
    var owner: String?

    var id: String { key }

    /// File extension in lower case, e.g. `epub`, `pdf`, `txt`.
    var fileExtension: String {
        let trimmed = format.trimmingCharacters(in: .whitespaces).lowercased()
        return trimmed.isEmpty ? "epub" : trimmed
    }

    /// Formats rendered by the Readium navigators.
    var isRenderable: Bool {
        ["epub", "pdf"].contains(fileExtension)
    }

    var tagList: [String] {
        guard let tags, !tags.isEmpty else { return [] }
        if let data = tags.data(using: .utf8),
           let array = try? JSONDecoder().decode([String].self, from: data)
        {
            return array
        }
        return tags
            .split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    enum CodingKeys: String, CodingKey {
        case key, name, author, description, md5, cover, format, publisher, size, page, path, charset
        case isbn, doubanId, tags, series, publishedAt, source, sourceUrl, rating, visibleToAll, owner
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "未命名"
        author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        md5 = try c.decodeIfPresent(String.self, forKey: .md5) ?? ""
        cover = try c.decodeIfPresent(String.self, forKey: .cover) ?? ""
        format = try c.decodeIfPresent(String.self, forKey: .format) ?? ""
        publisher = try c.decodeIfPresent(String.self, forKey: .publisher) ?? ""
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        page = try c.decodeIfPresent(Int.self, forKey: .page) ?? 0
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        charset = try c.decodeIfPresent(String.self, forKey: .charset) ?? ""
        isbn = try c.decodeIfPresent(String.self, forKey: .isbn)
        doubanId = try c.decodeIfPresent(String.self, forKey: .doubanId)
        tags = try c.decodeIfPresent(String.self, forKey: .tags)
        series = try c.decodeIfPresent(String.self, forKey: .series)
        publishedAt = try c.decodeIfPresent(String.self, forKey: .publishedAt)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        sourceUrl = try c.decodeIfPresent(String.self, forKey: .sourceUrl)
        rating = try c.decodeIfPresent(String.self, forKey: .rating)
        visibleToAll = try c.decodeIfPresent(Bool.self, forKey: .visibleToAll)
        owner = try c.decodeIfPresent(String.self, forKey: .owner)
    }
}

struct PagedBooks: Codable {
    var items: [LibraryBook]
    var total: Int
    var page: Int
    var pageSize: Int
}

struct LibraryTag: Codable, Identifiable, Equatable {
    var name: String
    var count: Int
    var id: String { name }
}

struct SessionUser: Codable, Equatable {
    var id: Int64
    var username: String
    var role: String
    var enabled: Bool?

    var isAdmin: Bool { role == "admin" }
}

struct LoginResponse: Codable {
    var authenticated: Bool
    var token: String?
    var expiresAt: Int64?
    var user: SessionUser?
}

// MARK: - Record models

/// A highlight / note row from `/api/library/records/notes`.
///
/// The server stores `date` and `tag` as JSON-encoded strings, so they are kept
/// as raw strings here and decoded lazily.
struct NoteRecord: Codable, Identifiable, Equatable {
    var key: String
    var bookKey: String
    var chapter: String
    var chapterIndex: Int
    var text: String
    var cfi: String
    var range: String
    var notes: String
    var date: String
    var percentage: String
    var color: String
    var tag: String
    var updatedAt: Int64?

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, bookKey, chapter, chapterIndex, text, cfi, range, notes, date, percentage, color, tag
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        bookKey = try c.decodeIfPresent(String.self, forKey: .bookKey) ?? ""
        chapter = try c.decodeIfPresent(String.self, forKey: .chapter) ?? ""
        chapterIndex = try c.decodeIfPresent(Int.self, forKey: .chapterIndex) ?? 0
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        cfi = try c.decodeIfPresent(String.self, forKey: .cfi) ?? ""
        range = try c.decodeIfPresent(String.self, forKey: .range) ?? ""
        notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        percentage = try c.decodeIfPresent(String.self, forKey: .percentage) ?? "0"
        color = try c.decodeIfPresent(String.self, forKey: .color) ?? ""
        tag = try c.decodeIfPresent(String.self, forKey: .tag) ?? ""
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updated_at)
    }

    init(key: String, bookKey: String, chapter: String, chapterIndex: Int, text: String,
         cfi: String, range: String = "", notes: String = "", date: String = "",
         percentage: String = "0", color: String = "", tag: String = "", updatedAt: Int64? = nil)
    {
        self.key = key
        self.bookKey = bookKey
        self.chapter = chapter
        self.chapterIndex = chapterIndex
        self.text = text
        self.cfi = cfi
        self.range = range
        self.notes = notes
        self.date = date
        self.percentage = percentage
        self.color = color
        self.tag = tag
        self.updatedAt = updatedAt
    }

    /// The Koodo accent colour, e.g. `background-#FEF3CD`.
    var styleType: String {
        color.split(separator: "-", maxSplits: 1).first.map(String.init) ?? "background"
    }

    /// The Koodo hex colour, e.g. `#FEF3CD`.
    var hexColor: String? {
        let parts = color.split(separator: "-", maxSplits: 1).map(String.init)
        return parts.count > 1 ? parts[1] : nil
    }

    var tagList: [String] {
        guard let data = tag.data(using: .utf8),
              let array = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return array
    }

    /// Parsed `Locator` when the stored CFI is a Readium-compatible JSON object.
    var parsedLocatorJSON: [String: Any]? {
        guard let data = cfi.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return object
    }
}

/// A bookmark row from `/api/library/records/bookmarks`.
struct BookmarkRecord: Codable, Identifiable, Equatable {
    var key: String
    var bookKey: String
    var cfi: String
    var label: String
    var percentage: String
    var chapter: String
    var updatedAt: Int64?

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, bookKey, cfi, label, percentage, chapter
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        bookKey = try c.decodeIfPresent(String.self, forKey: .bookKey) ?? ""
        cfi = try c.decodeIfPresent(String.self, forKey: .cfi) ?? ""
        label = try c.decodeIfPresent(String.self, forKey: .label) ?? ""
        percentage = try c.decodeIfPresent(String.self, forKey: .percentage) ?? "0"
        chapter = try c.decodeIfPresent(String.self, forKey: .chapter) ?? ""
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updated_at)
    }

    init(key: String, bookKey: String, cfi: String, label: String,
         percentage: String = "0", chapter: String = "", updatedAt: Int64? = nil)
    {
        self.key = key
        self.bookKey = bookKey
        self.cfi = cfi
        self.label = label
        self.percentage = percentage
        self.chapter = chapter
        self.updatedAt = updatedAt
    }
}

/// A reading-position row from `/api/library/records/record_locations`.
struct ReadingLocationRecord: Codable, Identifiable, Equatable {
    var bookKey: String
    var rawPayload: String
    var percentage: String
    var updatedAt: Int64?

    var id: String { bookKey }

    enum CodingKeys: String, CodingKey {
        case bookKey, payload, percentage
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        bookKey = try c.decodeIfPresent(String.self, forKey: .bookKey) ?? ""
        percentage = try c.decodeIfPresent(String.self, forKey: .percentage) ?? "0"
        updatedAt = try c.decodeIfPresent(Int64.self, forKey: .updated_at)
        if let text = (try? c.decodeIfPresent(String.self, forKey: .payload)) ?? nil {
            rawPayload = text
        } else if let object = (try? c.decodeIfPresent([String: AnyCodableValue].self, forKey: .payload)) ?? nil {
            let plain = object.mapValues { $0.foundationValue }
            if let data = try? JSONSerialization.data(withJSONObject: plain),
               let text = String(data: data, encoding: .utf8)
            {
                rawPayload = text
            } else {
                rawPayload = "{}"
            }
        } else {
            rawPayload = "{}"
        }
    }

    init(bookKey: String, rawPayload: String, percentage: String, updatedAt: Int64? = nil) {
        self.bookKey = bookKey
        self.rawPayload = rawPayload
        self.percentage = percentage
        self.updatedAt = updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(bookKey, forKey: .bookKey)
        try c.encode(rawPayload, forKey: .payload)
        try c.encode(percentage, forKey: .percentage)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    var payload: [String: Any] {
        guard let data = rawPayload.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    var progression: Double {
        Double(percentage) ?? 0
    }
}

/// Minimal `Any`-decoding shim so `payload` can be either a string or an object.
enum AnyCodableValue: Codable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([AnyCodableValue])
    case object([String: AnyCodableValue])

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            self = .null
        } else if let value = try? single.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? single.decode(Double.self) {
            self = .number(value)
        } else if let value = try? single.decode(String.self) {
            self = .string(value)
        } else if let value = try? single.decode([AnyCodableValue].self) {
            self = .array(value)
        } else {
            self = .object(try single.decode([String: AnyCodableValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        switch self {
        case let .string(value): try single.encode(value)
        case let .number(value): try single.encode(value)
        case let .bool(value): try single.encode(value)
        case .null: try single.encodeNil()
        case let .array(value): try single.encode(value)
        case let .object(value): try single.encode(value)
        }
    }

    var foundationValue: Any {
        switch self {
        case let .string(value): return value
        case let .number(value): return value
        case let .bool(value): return value
        case .null: return NSNull()
        case let .array(value): return value.map(\.foundationValue)
        case let .object(value): return value.mapValues { $0.foundationValue }
        }
    }
}
