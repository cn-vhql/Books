import Foundation

// MARK: - Errors

enum APIError: LocalizedError {
    case noServer
    case invalidURL(String)
    case unauthorized
    case server(Int, String)
    case decoding(String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .noServer: return "尚未配置服务器地址"
        case let .invalidURL(text): return "地址无效：\(text)"
        case .unauthorized: return "登录已过期，请重新登录"
        case let .server(code, message): return "服务器错误 \(code)：\(message)"
        case let .decoding(message): return "数据解析失败：\(message)"
        case let .transport(message): return "网络请求失败：\(message)"
        }
    }
}

// MARK: - Client

/// Thin async wrapper around the Books HTTP API.
final class APIClient {
    static let shared = APIClient()

    private let session: URLSession
    private let decoder = JSONDecoder()

    /// Token is injected by `AppStore` whenever a new session starts.
    var config: ServerConfig = .empty

    private init() {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        configuration.httpCookieStorage = HTTPCookieStorage.shared
        configuration.httpShouldSetCookies = true
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
        decoder.keyDecodingStrategy = .useDefaultKeys
    }

    // MARK: Request plumbing

    func url(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard let base = config.normalizedBaseURL else { throw APIError.noServer }
        guard var components = URLComponents(url: base.appendingPathComponent(path.hasPrefix("/") ? String(path.dropFirst()) : path), resolvingAgainstBaseURL: false) else {
            throw APIError.invalidURL(path)
        }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query
        }
        guard let url = components.url else { throw APIError.invalidURL(path) }
        return url
    }

    func request(_ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil) throws -> URLRequest {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if body != nil {
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        if !config.token.isEmpty {
            request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
            request.setValue(config.token, forHTTPHeaderField: "X-Session-Token")
        }
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError.transport("响应格式异常")
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                throw APIError.unauthorized
            }
            guard (200..<300).contains(http.statusCode) else {
                let text = String(data: data, encoding: .utf8) ?? ""
                throw APIError.server(http.statusCode, text.isEmpty ? "未知错误" : String(text.prefix(200)))
            }
            return (data, http)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
    }

    private func getJSON<T: Decodable>(_ path: String, query: [URLQueryItem] = []) async throws -> T {
        let (data, _) = try await send(try request(path, query: query))
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    private func sendJSON<T: Decodable>(_ path: String, method: String, payload: Any) async throws -> T {
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await send(try request(path, method: method, body: body))
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(String(describing: error))
        }
    }

    @discardableResult
    private func sendEmpty(_ path: String, method: String, payload: Any? = nil) async throws -> Data {
        var body: Data?
        if let payload {
            body = try JSONSerialization.data(withJSONObject: payload)
        }
        let (data, _) = try await send(try request(path, method: method, body: body))
        return data
    }

    // MARK: Session

    func serverStatus() async throws -> [String: Any] {
        let (data, _) = try await send(try request("/api/library/session"))
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    func login(baseURL: String, username: String, password: String) async throws -> LoginResponse {
        var previous = config
        previous.baseURL = baseURL
        let saved = config
        config = previous
        defer { config = saved }

        let response: LoginResponse = try await sendJSON(
            "/api/library/session",
            method: "POST",
            payload: ["username": username, "password": password]
        )
        guard response.authenticated, let token = response.token, !token.isEmpty else {
            throw APIError.unauthorized
        }
        return response
    }

    func logout() async {
        _ = try? await sendEmpty("/api/library/session", method: "DELETE")
    }

    // MARK: Library

    func books(page: Int = 1, pageSize: Int = 24, query: String = "", tag: String = "",
               sort: String = "id", order: String = "desc") async throws -> PagedBooks
    {
        var items = [
            URLQueryItem(name: "page", value: String(page)),
            URLQueryItem(name: "pageSize", value: String(pageSize)),
        ]
        if !query.isEmpty { items.append(URLQueryItem(name: "q", value: query)) }
        if !tag.isEmpty { items.append(URLQueryItem(name: "tag", value: tag)) }
        if !sort.isEmpty { items.append(URLQueryItem(name: "sort", value: sort)) }
        if !order.isEmpty { items.append(URLQueryItem(name: "order", value: order)) }
        return try await getJSON("/api/library/books", query: items)
    }

    func tags() async throws -> [LibraryTag] {
        try await getJSON("/api/library/tags")
    }

    func bookDetail(key: String) async throws -> LibraryBook {
        struct Envelope: Decodable { let book: LibraryBook }
        let envelope: Envelope = try await getJSON("/api/library/books/\(key)")
        return envelope.book
    }

    // MARK: Records

    enum RecordType: String {
        case notes
        case bookmarks
        case recordLocations = "record_locations"

        var jsonKey: String { rawValue }
    }

    func notes(bookKey: String? = nil) async throws -> [NoteRecord] {
        if let bookKey {
            return try await getJSON("/api/library/records/notes/by-book/\(bookKey)")
        }
        return try await getJSON("/api/library/records/notes")
    }

    func bookmarks(bookKey: String? = nil) async throws -> [BookmarkRecord] {
        if let bookKey {
            return try await getJSON("/api/library/records/bookmarks/by-book/\(bookKey)")
        }
        return try await getJSON("/api/library/records/bookmarks")
    }

    func recordLocations() async throws -> [ReadingLocationRecord] {
        try await getJSON("/api/library/records/record_locations")
    }

    func recordLocation(bookKey: String) async throws -> ReadingLocationRecord? {
        struct Envelope: Decodable { let record: ReadingLocationRecord? }
        let envelope: Envelope = try await getJSON("/api/library/records/record_locations/by-book/\(bookKey)")
        return envelope.record
    }

    func createNote(_ note: NoteRecord) async throws -> NoteRecord {
        let payload = notePayload(note)
        return try await sendJSON("/api/library/records/notes", method: "POST", payload: payload)
    }

    func updateNote(_ note: NoteRecord) async throws -> NoteRecord {
        let payload = notePayload(note)
        return try await sendJSON("/api/library/records/notes/\(note.key)", method: "PUT", payload: payload)
    }

    func deleteNote(key: String) async throws {
        try await sendEmpty("/api/library/records/notes/\(key)", method: "DELETE")
    }

    func createBookmark(_ bookmark: BookmarkRecord) async throws -> BookmarkRecord {
        try await sendJSON("/api/library/records/bookmarks", method: "POST", payload: bookmarkPayload(bookmark))
    }

    func deleteBookmark(key: String) async throws {
        try await sendEmpty("/api/library/records/bookmarks/\(key)", method: "DELETE")
    }

    func saveProgress(bookKey: String, payload: [String: Any], percentage: String) async throws {
        let body: [String: Any] = [
            "bookKey": bookKey,
            "key": bookKey,
            "payload": payload,
            "percentage": percentage,
        ]
        _ = try? await sendEmpty("/api/library/records/record_locations/\(bookKey)", method: "PUT", payload: body)
    }

    func deleteProgress(bookKey: String) async throws {
        try await sendEmpty("/api/library/records/record_locations/\(bookKey)", method: "DELETE")
    }

    // MARK: Payload shaping

    /// The server stores `date` / `tag` through `marshalJSONValue`, so they must be
    /// JSON-encoded strings rather than raw objects.
    private func notePayload(_ note: NoteRecord) -> [String: Any] {
        var body: [String: Any] = [
            "key": note.key,
            "bookKey": note.bookKey,
            "chapter": note.chapter,
            "chapterIndex": note.chapterIndex,
            "text": note.text,
            "cfi": note.cfi,
            "range": note.range,
            "notes": note.notes,
            "date": note.date,
            "percentage": note.percentage,
            "color": note.color,
            "tag": note.tag,
        ]
        if let updatedAt = note.updatedAt {
            body["updated_at"] = updatedAt
        }
        return body
    }

    private func bookmarkPayload(_ bookmark: BookmarkRecord) -> [String: Any] {
        var body: [String: Any] = [
            "key": bookmark.key,
            "bookKey": bookmark.bookKey,
            "cfi": bookmark.cfi,
            "label": bookmark.label,
            "percentage": bookmark.percentage,
            "chapter": bookmark.chapter,
        ]
        if let updatedAt = bookmark.updatedAt {
            body["updated_at"] = updatedAt
        }
        return body
    }

    // MARK: Asset download

    /// Downloads a book file and reports progress as a 0...1 fraction on the main queue.
    func downloadBook(_ book: LibraryBook, to destination: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let request = try request("/api/library/books/\(book.key)/file")
        let downloader = BookDownloader(destination: destination, onProgress: onProgress)
        return try await downloader.start(session: session, request: request)
    }

    /// Fetches cover image data for a book key.
    func coverData(for book: LibraryBook) async throws -> Data {
        let request = try request("/api/library/books/\(book.key)/cover")
        let (data, _) = try await send(request)
        return data
    }

    /// Cover URL usable directly by `AsyncImage`.
    func coverURL(for book: LibraryBook) -> URL? {
        guard !config.token.isEmpty else { return nil }
        return try? url("/api/library/books/\(book.key)/cover")
    }
}

// MARK: - Download helper

/// Owns a `URLSessionDownloadTask` and its progress observation, so the
/// observation outlives the call that created it.
private final class BookDownloader: NSObject {
    private let destination: URL
    private let onProgress: @Sendable (Double) -> Void
    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?
    private var continuation: CheckedContinuation<Void, Error>?

    init(destination: URL, onProgress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.onProgress = onProgress
    }

    func start(session: URLSession, request: URLRequest) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let task = session.downloadTask(with: request) { [weak self] temporaryURL, response, error in
                self?.finish(temporaryURL: temporaryURL, response: response, error: error)
            }
            self.task = task
            observation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                self?.onProgress(progress.fractionCompleted)
            }
            task.resume()
        }
    }

    private func finish(temporaryURL: URL?, response: URLResponse?, error: Error?) {
        defer {
            task = nil
            observation = nil
        }
        guard let continuation else { return }
        self.continuation = nil

        if let error {
            continuation.resume(throwing: APIError.transport(error.localizedDescription))
            return
        }
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            continuation.resume(throwing: APIError.server(code, "下载失败"))
            return
        }
        guard let temporaryURL else {
            continuation.resume(throwing: APIError.transport("临时文件缺失"))
            return
        }
        do {
            let directory = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: temporaryURL, to: destination)
            continuation.resume()
        } catch {
            continuation.resume(throwing: APIError.transport(error.localizedDescription))
        }
    }
}
