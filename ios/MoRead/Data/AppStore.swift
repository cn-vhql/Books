import Combine
import Foundation
import SwiftUI

/// Global app state: session, library cache, reading settings and records.
@MainActor
final class AppStore: ObservableObject {
    static let shared = AppStore()

    // MARK: Session

    @Published private(set) var config: ServerConfig = .empty
    @Published private(set) var user: SessionUser?

    var isLoggedIn: Bool { config.isLoggedIn }

    // MARK: Library

    @Published var books: [LibraryBook] = []
    @Published var tags: [LibraryTag] = []
    @Published var isLoadingLibrary = false
    @Published var libraryError: String?
    @Published var hasMorePages = true
    @Published var searchText: String = ""
    @Published var selectedTag: String = ""

    private var currentPage = 0
    private let pageSize = 30

    // MARK: Records

    @Published var notes: [NoteRecord] = []
    @Published var bookmarks: [BookmarkRecord] = []
    @Published var progressByBook: [String: ReadingLocationRecord] = [:]

    // MARK: Settings

    @Published var settings: ReadingSettings = .init() {
        didSet { persistSettings() }
    }

    // MARK: Downloads

    @Published var downloadProgress: [String: Double] = [:]
    @Published var downloadingBooks: Set<String> = []

    // MARK: Lifecycle

    private init() {
        loadPersistedState()
        APIClient.shared.config = config
    }

    // MARK: Persistence

    private let configKey = "moread.serverConfig"
    private let userKey = "moread.sessionUser"
    private let settingsKey = "moread.readingSettings"

    private func loadPersistedState() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: configKey),
           let stored = try? JSONDecoder().decode(ServerConfig.self, from: data)
        {
            config = stored
        }
        if let data = defaults.data(forKey: userKey),
           let stored = try? JSONDecoder().decode(SessionUser.self, from: data)
        {
            user = stored
        }
        if let data = defaults.data(forKey: settingsKey),
           let stored = try? JSONDecoder().decode(ReadingSettings.self, from: data)
        {
            settings = stored
        }
    }

    private func persistSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: settingsKey)
    }

    private func persistSession() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: configKey)
        }
        if let data = try? JSONEncoder().encode(user) {
            defaults.set(data, forKey: userKey)
        }
        APIClient.shared.config = config
    }

    // MARK: Auth

    /// Validates a server address before the user types credentials.
    func probeServer(_ address: String) async throws -> String {
        var probe = ServerConfig.empty
        probe.baseURL = address
        guard let base = probe.normalizedBaseURL else { throw APIError.invalidURL(address) }

        let request = URLRequest(url: base.appendingPathComponent("api/library/session"))
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.transport("响应格式异常") }
        if http.statusCode != 200 {
            throw APIError.server(http.statusCode, "该地址不是 Books 服务器")
        }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           object["authenticated"] != nil
        {
            return base.absoluteString
        }
        throw APIError.decoding("未找到 Books 服务接口")
    }

    func login(address: String, username: String, password: String) async throws {
        let normalized = try await probeServer(address)
        let response = try await APIClient.shared.login(baseURL: normalized, username: username, password: password)
        guard let token = response.token else { throw APIError.unauthorized }

        config = ServerConfig(
            baseURL: normalized,
            token: token,
            expiresAt: response.expiresAt ?? 0,
            username: response.user?.username ?? username
        )
        user = response.user
        persistSession()
    }

    func logout() {
        Task { await APIClient.shared.logout() }
        config = .empty
        user = nil
        books = []
        tags = []
        notes = []
        bookmarks = []
        progressByBook = [:]
        currentPage = 0
        hasMorePages = true
        persistSession()
    }

    /// Called when the server rejects our token.
    func handleUnauthorized() {
        guard isLoggedIn else { return }
        config.token = ""
        user = nil
        persistSession()
    }

    // MARK: Library loading

    func reloadLibrary() async {
        currentPage = 0
        hasMorePages = true
        books = []
        await loadNextPage()
        await loadTags()
    }

    func loadNextPage() async {
        guard !isLoadingLibrary, hasMorePages else { return }
        isLoadingLibrary = true
        defer { isLoadingLibrary = false }

        let nextPage = currentPage + 1
        do {
            let paged = try await APIClient.shared.books(
                page: nextPage,
                pageSize: pageSize,
                query: searchText,
                tag: selectedTag
            )
            if nextPage == 1 {
                books = paged.items
            } else {
                let known = Set(books.map(\.key))
                books.append(contentsOf: paged.items.filter { !known.contains($0.key) })
            }
            currentPage = nextPage
            hasMorePages = books.count < paged.total && !paged.items.isEmpty
            libraryError = nil
        } catch APIError.unauthorized {
            handleUnauthorized()
            libraryError = "登录已过期"
        } catch {
            libraryError = error.localizedDescription
            hasMorePages = false
        }
    }

    func loadTags() async {
        do {
            tags = try await APIClient.shared.tags()
        } catch {
            // Non-fatal: the tag filter just stays empty.
        }
    }

    func search(_ text: String) async {
        searchText = text
        await reloadLibrary()
    }

    func filter(by tag: String) async {
        selectedTag = tag
        await reloadLibrary()
    }

    // MARK: Records

    func refreshRecords() async {
        do { notes = try await APIClient.shared.notes() } catch { }
        do { bookmarks = try await APIClient.shared.bookmarks() } catch { }
        do {
            let locations = try await APIClient.shared.recordLocations()
            progressByBook = Dictionary(uniqueKeysWithValues: locations.map { ($0.bookKey, $0) })
        } catch { }
    }

    func notes(for bookKey: String) async -> [NoteRecord] {
        (try? await APIClient.shared.notes(bookKey: bookKey)) ?? []
    }

    func bookmarks(for bookKey: String) async -> [BookmarkRecord] {
        (try? await APIClient.shared.bookmarks(bookKey: bookKey)) ?? []
    }

    func progress(for bookKey: String) -> Double {
        if let record = progressByBook[bookKey] {
            return record.progression
        }
        return 0
    }

    func addNote(_ note: NoteRecord) async throws -> NoteRecord {
        let saved = try await APIClient.shared.createNote(note)
        notes.insert(saved, at: 0)
        return saved
    }

    func updateNote(_ note: NoteRecord) async throws {
        let saved = try await APIClient.shared.updateNote(note)
        if let index = notes.firstIndex(where: { $0.key == saved.key }) {
            notes[index] = saved
        }
    }

    func deleteNote(_ note: NoteRecord) async {
        try? await APIClient.shared.deleteNote(key: note.key)
        notes.removeAll { $0.key == note.key }
    }

    func addBookmark(_ bookmark: BookmarkRecord) async throws {
        let saved = try await APIClient.shared.createBookmark(bookmark)
        bookmarks.insert(saved, at: 0)
    }

    func deleteBookmark(_ bookmark: BookmarkRecord) async {
        try? await APIClient.shared.deleteBookmark(key: bookmark.key)
        bookmarks.removeAll { $0.key == bookmark.key }
    }

    func saveProgress(bookKey: String, payload: [String: Any], percentage: Double) async {
        let clamped = min(max(percentage, 0), 1)
        try? await APIClient.shared.saveProgress(
            bookKey: bookKey,
            payload: payload,
            percentage: String(format: "%.4f", clamped)
        )
        // Keep the local mirror fresh so the shelf shows progress immediately.
        let mirror = ReadingLocationRecord(
            bookKey: bookKey,
            rawPayload: (try? JSONSerialization.data(withJSONObject: payload))
                .flatMap { String(data: $0, encoding: .utf8) } ?? "{}",
            percentage: String(format: "%.4f", clamped),
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        progressByBook[bookKey] = mirror
    }

    // MARK: Downloads

    func book(for key: String) -> LibraryBook? {
        books.first { $0.key == key }
    }

    func download(_ book: LibraryBook) async {
        guard !downloadingBooks.contains(book.key) else { return }
        downloadingBooks.insert(book.key)
        downloadProgress[book.key] = 0
        defer {
            downloadingBooks.remove(book.key)
            downloadProgress[book.key] = nil
        }
        do {
            try await APIClient.shared.downloadBook(book, to: BookStore.bookFileURL(for: book)) { [weak self] fraction in
                Task { @MainActor in
                    self?.downloadProgress[book.key] = fraction
                }
            }
            await cacheCover(for: book)
        } catch {
            libraryError = "下载失败：\(error.localizedDescription)"
        }
    }

    func cacheCover(for book: LibraryBook) async {
        guard !book.cover.isEmpty else { return }
        guard BookStore.cachedCover(for: book.key) == nil else { return }
        if let data = try? await APIClient.shared.coverData(for: book) {
            BookStore.saveCover(data, for: book.key)
        }
    }

    func removeDownload(_ book: LibraryBook) {
        BookStore.removeBook(book)
    }

    // MARK: Helpers

    /// A cover image if we have one cached, otherwise nil.
    func localCover(for book: LibraryBook) -> UIImage? {
        BookStore.cachedCover(for: book.key)
    }

    var continueReadingBook: LibraryBook? {
        let withProgress = books.filter { progress(for: $0.key) > 0.001 }
        return withProgress.max { lhs, rhs in
            let left = progressByBook[lhs.key]?.updatedAt ?? 0
            let right = progressByBook[rhs.key]?.updatedAt ?? 0
            return left < right
        }
    }
}
