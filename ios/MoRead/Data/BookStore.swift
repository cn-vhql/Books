import Foundation
import UIKit

/// On-disk layout for downloaded books and their covers.
///
/// ```
/// Application Support/
///   Books/<bookKey>.<ext>      downloaded publication files
///   Covers/<bookKey>.img       cached cover images
/// ```
enum BookStore {
    static let fileManager = FileManager.default

    // MARK: Directories

    static var supportDirectory: URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let url = base.appendingPathComponent("MoRead", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var booksDirectory: URL {
        let url = supportDirectory.appendingPathComponent("Books", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var coversDirectory: URL {
        let url = supportDirectory.appendingPathComponent("Covers", isDirectory: true)
        try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: Paths

    static func bookFileURL(for book: LibraryBook) -> URL {
        let ext = book.fileExtension
        return booksDirectory.appendingPathComponent(safeName(book.key)).appendingPathExtension(ext)
    }

    static func coverURL(for bookKey: String) -> URL {
        coversDirectory.appendingPathComponent(safeName(bookKey)).appendingPathExtension("img")
    }

    /// Book keys are md5-like already, but keep the path safe regardless.
    private static func safeName(_ key: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = key.unicodeScalars.map { allowed.contains($0) ? Character($0) : "_" }
        return cleaned.isEmpty ? "book" : String(cleaned)
    }

    // MARK: State

    static func isDownloaded(_ book: LibraryBook) -> Bool {
        fileManager.fileExists(atPath: bookFileURL(for: book).path)
    }

    static func localFileFor(_ book: LibraryBook) -> URL? {
        let url = bookFileURL(for: book)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    static func removeBook(_ book: LibraryBook) {
        try? fileManager.removeItem(at: bookFileURL(for: book))
    }

    static func sizeOfDownloadedBooks() -> Int64 {
        let urls = (try? fileManager.contentsOfDirectory(at: booksDirectory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return urls.reduce(into: Int64(0)) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
    }

    // MARK: Covers

    static func saveCover(_ data: Data, for bookKey: String) {
        try? data.write(to: coverURL(for: bookKey), options: .atomic)
    }

    static func cachedCover(for bookKey: String) -> UIImage? {
        let url = coverURL(for: bookKey)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
}
