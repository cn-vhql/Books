import Combine
import Foundation
import ReadiumShared
import ReadiumNavigator
import UIKit

/// One entry in the flattened table of contents.
struct ReaderChapter: Identifiable, Hashable {
    let index: Int
    let title: String
    let href: String
    let level: Int

    var id: Int { index }
}

/// Drives a single reading session for either an EPUB/PDF publication or a
/// plain-text file.
@MainActor
final class ReaderViewModel: ObservableObject {
    // MARK: Input

    let book: LibraryBook

    // MARK: Published state

    /// Set for Readium-backed books (EPUB, PDF).
    @Published private(set) var publication: Publication?
    /// Owns the Readium navigator once the publication is open.
    @Published private(set) var navigator: PublicationNavigator?
    /// Set for plain-text books.
    @Published private(set) var textBook: TextBook?

    @Published private(set) var chapters: [ReaderChapter] = []
    @Published private(set) var isLoading = true
    @Published var loadError: String?

    @Published var currentProgression: Double = 0
    @Published var currentChapterTitle: String = ""
    @Published var currentPosition: Int = 0
    @Published var totalPositions: Int = 0

    @Published var notes: [NoteRecord] = []
    @Published var bookmarks: [BookmarkRecord] = []

    /// Vertical offset (in points) reserved for the status bar overlay.
    @Published var topInset: CGFloat = 0
    @Published var bottomInset: CGFloat = 0

    /// Set while the user is dragging the progress slider.
    @Published var isScrubbing = false

    // MARK: Internal

    let fileURL: URL
    private let store: AppStore
    private var positionIndex: [String: Locator] = [:]
    private var lastSavedAt: Date = .distantPast
    private var saveTask: Task<Void, Never>?
    private var startedAt = Date()

    /// Set once the navigator reported a reading position, which only happens
    /// after the web view laid the content out. A navigator that never gets
    /// there leaves a blank page, so the reader watches it.
    @Published private(set) var contentReady = false

    /// Locator to restore on open (from the server or a bookmark).
    private(set) var initialLocator: Locator?
    /// Chapter/page to restore for plain-text books.
    private(set) var initialTextPosition: TextPosition?

    struct TextPosition: Codable, Hashable {
        var chapterIndex: Int
        var pageIndex: Int
    }

    init(book: LibraryBook, store: AppStore) {
        self.book = book
        self.store = store
        self.fileURL = BookStore.bookFileURL(for: book)
    }

    func markContentReady() {
        if !contentReady { contentReady = true }
    }

    // MARK: Loading

    func load() async {
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            loadError = "书籍尚未下载到本地"
            return
        }

        if book.fileExtension == "txt" || book.fileExtension == "md" {
            await loadPlainText()
        } else if book.isRenderable {
            await loadPublication()
        } else {
            loadError = "暂不支持 \(book.fileExtension.uppercased()) 格式，请转换为 EPUB 或 TXT"
        }

        await loadRecords()
    }

    private func loadPlainText() async {
        let url = fileURL
        let parsed = await Task.detached(priority: .userInitiated) { () -> TextBook? in
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return TextBookParser.parse(data: data)
        }.value

        guard let parsed, !parsed.chapters.isEmpty else {
            loadError = "无法解析文本内容"
            return
        }
        textBook = parsed
        chapters = parsed.chapters.map {
            ReaderChapter(index: $0.index, title: $0.title, href: "chapter-\($0.index)", level: 0)
        }
        if let saved = restoredTextPosition() {
            initialTextPosition = saved
            currentPosition = saved.chapterIndex
            currentChapterTitle = parsed.chapters[safe: saved.chapterIndex]?.title ?? ""
        }
    }

    private func loadPublication() async {
        do {
            let opened = try await PublicationLoader.shared.open(url: fileURL)
            publication = opened
            initialLocator = await restoredLocator(for: opened)
            chapters = await flattenTOC(of: opened)
            if let positions = try? await opened.positions().get() {
                for locator in positions {
                    let key = locator.href.string
                    if positionIndex[key] == nil {
                        positionIndex[key] = locator
                    }
                }
                totalPositions = positions.count
            }

            // Build the navigator here rather than in a view callback, so a
            // failure surfaces as an error instead of a blank reading page.
            let navigator = PublicationNavigator(model: self)
            try navigator.build()
            guard navigator.controller != nil else {
                loadError = "无法创建阅读器视图"
                return
            }
            self.navigator = navigator
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func flattenTOC(of publication: Publication) async -> [ReaderChapter] {
        guard let links = try? await publication.tableOfContents().get(), !links.isEmpty else {
            return []
        }
        var result: [ReaderChapter] = []
        func walk(_ link: ReadiumShared.Link, level: Int) {
            let title = (link.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            result.append(ReaderChapter(
                index: result.count,
                title: title.isEmpty ? "未命名章节" : title,
                href: link.href,
                level: level
            ))
            for child in link.children {
                walk(child, level: level + 1)
            }
        }
        for link in links {
            walk(link, level: 0)
        }
        return result
    }

    // MARK: Restoring position

    private func restoredTextPosition() -> TextPosition? {
        guard let record = store.progressByBook[book.key] else { return nil }
        let payload = record.payload
        if let chapterIndex = payload["chapterIndex"] as? Int,
           let pageIndex = payload["pageIndex"] as? Int
        {
            return TextPosition(chapterIndex: chapterIndex, pageIndex: pageIndex)
        }
        if let number = payload["chapterIndex"] as? Double {
            return TextPosition(chapterIndex: Int(number), pageIndex: (payload["pageIndex"] as? Double).map(Int.init) ?? 0)
        }
        return nil
    }

    private func restoredLocator(for publication: Publication) async -> Locator? {
        let candidates: [Locator] = {
            var list: [Locator] = []
            if let record = store.progressByBook[book.key] {
                list.append(contentsOf: locatorsFromPayload(record.payload))
            }
            if let raw = store.bookmarks.first(where: { $0.bookKey == book.key })?.cfi,
               let locator = decodeLocator(raw)
            {
                list.append(locator)
            }
            return list
        }()

        for candidate in candidates {
            if let located = await publication.locate(candidate) {
                return located
            }
        }
        return nil
    }

    private func locatorsFromPayload(_ payload: [String: Any]) -> [Locator] {
        var result: [Locator] = []
        if let raw = payload["locator"] as? String, let locator = decodeLocator(raw) {
            result.append(locator)
        }
        if let raw = payload["cfi"] as? String, let locator = decodeLocator(raw) {
            result.append(locator)
        }
        // Koodo stores a bookLocation JSON with an href + cfi.
        if let chapterHref = payload["chapterHref"] as? String,
           let href = AnyURL(legacyHREF: chapterHref)
        {
            let progression = payload["percentage"].flatMap { Double("\($0)") }
            let cssSelector = payload["cfi"] as? String
            var locations = Locator.Locations()
            locations.progression = progression
            if let cssSelector, cssSelector.hasPrefix("#") {
                locations.fragments = [String(cssSelector.dropFirst())]
            }
            result.append(Locator(href: href, mediaType: MediaType.xhtml, locations: locations))
        }
        return result
    }

    private func decodeLocator(_ raw: String) -> Locator? {
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let value = JSONValue(object),
              let locator = try? Locator(json: value, warnings: nil)
        else { return nil }
        return locator
    }

    // MARK: Records

    private func loadRecords() async {
        notes = await store.notes(for: book.key)
        bookmarks = await store.bookmarks(for: book.key)
    }

    // MARK: Location updates

    func handleLocationChange(_ locator: Locator) {
        guard !isScrubbing else { return }
        let progression = locator.locations.totalProgression ?? 0
        currentProgression = min(max(progression, 0), 1)
        if let title = locator.title, !title.isEmpty {
            currentChapterTitle = title
        } else {
            currentChapterTitle = chapterTitle(for: locator) ?? currentChapterTitle
        }
        if let position = locator.locations.position {
            currentPosition = position
        }
        scheduleSave(locator: locator)
    }

    func handleTextPosition(chapterIndex: Int, pageIndex: Int, totalPagesInChapter: Int, progression: Double) {
        guard !isScrubbing else { return }
        currentProgression = min(max(progression, 0), 1)
        currentPosition = chapterIndex
        currentChapterTitle = chapters[safe: chapterIndex]?.title ?? currentChapterTitle
        scheduleTextSave(chapterIndex: chapterIndex, pageIndex: pageIndex)
        _ = totalPagesInChapter
    }

    private func chapterTitle(for locator: Locator) -> String? {
        let href = locator.href.string
        guard let chapter = chapters.last(where: { href.hasPrefix($0.href) || $0.href.hasPrefix(href) }) else {
            return nil
        }
        return chapter.title
    }

    private func scheduleSave(locator: Locator) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.persist(locator: locator)
        }
    }

    private func scheduleTextSave(chapterIndex: Int, pageIndex: Int) {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, let self else { return }
            await self.persistText(chapterIndex: chapterIndex, pageIndex: pageIndex)
        }
    }

    private func persist(locator: Locator) async {
        let text = encoded(locator)
        guard !text.isEmpty else { return }
        let payload: [String: Any] = [
            "locator": text,
            "cfi": text,
            "chapterHref": locator.href.string,
            "chapterTitle": currentChapterTitle,
            "percentage": currentProgression,
            "text": locator.text.highlight ?? "",
        ]
        await store.saveProgress(bookKey: book.key, payload: payload, percentage: currentProgression)
        lastSavedAt = Date()
    }

    private func persistText(chapterIndex: Int, pageIndex: Int) async {
        let payload: [String: Any] = [
            "chapterIndex": chapterIndex,
            "pageIndex": pageIndex,
            "chapterTitle": chapters[safe: chapterIndex]?.title ?? "",
            "percentage": currentProgression,
        ]
        await store.saveProgress(bookKey: book.key, payload: payload, percentage: currentProgression)
        lastSavedAt = Date()
    }

    func flushProgress() {
        saveTask?.cancel()
        if let publication, let locator = publicationLocation {
            Task { await persist(locator: locator) }
        } else if textBook != nil {
            Task { await persistText(chapterIndex: activeTextChapter, pageIndex: activeTextPage) }
        }
    }

    // MARK: Navigation intents (consumed by the views)

    /// Set when the user picks a chapter; the navigator observes and clears it.
    @Published var pendingChapterLocator: Locator?
    @Published var pendingChapterIndex: Int?
    /// Set when the user scrubs the progress slider.
    @Published var pendingProgression: Double?
    /// Set when the user creates a bookmark; the navigator snapshots the location.
    @Published var bookmarkRequestID = 0

    var publicationLocation: Locator?

    var activeTextChapter: Int = 0
    var activeTextPage: Int = 0

    func goToProgression(_ value: Double) {
        pendingProgression = min(max(value, 0), 1)
    }

    func goToChapter(_ chapter: ReaderChapter) async {
        if let publication {
            guard let href = AnyURL(legacyHREF: chapter.href) else { return }
            let link = ReadiumShared.Link(href: chapter.href, mediaType: MediaType.xhtml)
            if let locator = await publication.locate(link) {
                pendingChapterLocator = locator
            } else {
                pendingChapterLocator = Locator(href: href, mediaType: MediaType.xhtml)
            }
        } else {
            pendingChapterIndex = chapter.index
        }
    }

    // MARK: Notes

    func addNote(text: String, locator: Locator?, color: HighlightColor, note: String, chapterTitle: String) async {
        let cfi = encoded(locator)
        let now = currentDateJSON()
        let record = NoteRecord(
            key: UUID().uuidString.replacingOccurrences(of: "-", with: ""),
            bookKey: book.key,
            chapter: chapterTitle.isEmpty ? currentChapterTitle : chapterTitle,
            chapterIndex: max(currentPosition, 0),
            text: text,
            cfi: cfi,
            range: "",
            notes: note,
            date: now,
            percentage: String(format: "%.4f", currentProgression),
            color: color.koodoValue,
            tag: "[]",
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        if let saved = try? await store.addNote(record) {
            notes.insert(saved, at: 0)
        } else {
            notes.insert(record, at: 0)
        }
    }

    func deleteNote(_ record: NoteRecord) async {
        await store.deleteNote(record)
        notes.removeAll { $0.key == record.key }
    }

    func updateNoteBody(_ record: NoteRecord, body: String) async {
        var updated = record
        updated.notes = body
        updated.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
        try? await store.updateNote(updated)
        if let index = notes.firstIndex(where: { $0.key == record.key }) {
            notes[index] = updated
        }
    }

    func addBookmark(locator: Locator?, label: String) async throws {
        let cfi = encoded(locator)
        let record = BookmarkRecord(
            key: UUID().uuidString.replacingOccurrences(of: "-", with: ""),
            bookKey: book.key,
            cfi: cfi,
            label: label,
            percentage: String(format: "%.4f", currentProgression),
            chapter: currentChapterTitle,
            updatedAt: Int64(Date().timeIntervalSince1970 * 1000)
        )
        try await store.addBookmark(record)
        bookmarks.insert(record, at: 0)
    }

    func deleteBookmark(_ record: BookmarkRecord) async {
        await store.deleteBookmark(record)
        bookmarks.removeAll { $0.key == record.key }
    }

    private func currentDateJSON() -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        let object: [String: Any] = [
            "year": components.year ?? 2026,
            "month": components.month ?? 1,
            "day": components.day ?? 1,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return "" }
        return text
    }

    /// Serializes a locator to JSON text for storage in the server's `cfi` field.
    private func encoded(_ locator: Locator?) -> String {
        guard let locator, let text = try? locator.jsonString() else { return "" }
        return text
    }

    // MARK: Reading time

    var sessionMinutes: Int {
        Int(Date().timeIntervalSince(startedAt) / 60)
    }

    // MARK: Helpers

    /// Current reading preferences, forwarded from the global store.
    var storeSettings: ReadingSettings { store.settings }

    /// Decodes a locator stored by the server in the `cfi` column.
    func locator(fromStorage raw: String) -> Locator? {
        decodeLocator(raw)
    }

    /// All notes that can be drawn as decorations in the EPUB navigator.
    var highlightDecorations: [(NoteRecord, Locator)] {
        notes.compactMap { note in
            guard let locator = decodeLocator(note.cfi) else { return nil }
            return (note, locator)
        }
    }
}

// MARK: - Utilities

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
