import SwiftUI
import UIKit

/// A vertically-paged plain-text reader with WeRead-style pagination, tap zones
/// and text selection support.
struct TextReaderView: View {
    @ObservedObject var model: ReaderViewModel
    @ObservedObject var store: AppStore

    let onTapCenter: () -> Void
    let chapterIndex: Int
    let onPageChanged: (Int, Int, Int) -> Void

    @State private var pageIndex: Int = 0
    @State private var pages: [String] = []
    @State private var dragOffset: CGFloat = 0
    @State private var isDragging = false

    private var settings: ReadingSettings { store.settings }

    var body: some View {
        GeometryReader { geometry in
            let layout = TextPagination.Layout(
                size: geometry.size,
                fontSize: settings.fontSize,
                lineHeight: settings.lineHeight,
                letterSpacing: settings.letterSpacing,
                paragraphSpacing: settings.paragraphSpacing,
                fontName: FontChoice.choice(for: settings.fontFamilyKey).systemName,
                theme: settings.theme
            )

            ZStack {
                settings.theme.backgroundColor.ignoresSafeArea()

                if let chapter = model.textBook?.chapters[safe: chapterIndex] {
                    let computed = TextPagination.paginate(text: chapter.body, layout: layout)
                    content(pages: computed.pages, layout: layout, width: geometry.size.width)
                        .onAppear { sync(pages: computed.pages, initial: true) }
                        .onChange(of: computed.pages.count) { _ in sync(pages: computed.pages, initial: false) }
                } else {
                    ProgressView().tint(settings.theme.secondaryColor)
                }

                // Invisible tap / drag layer, above the text so it owns touches.
                interactionLayer(size: geometry.size)
            }
        }
        .onChange(of: chapterIndex) { _ in
            pageIndex = 0
            dragOffset = 0
        }
    }

    // MARK: Content

    private func content(pages: [String], layout: TextPagination.Layout, width: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(pages[safe: pageIndex] ?? "")
                .font(Font(layout.font))
                .foregroundStyle(settings.theme.textColor)
                .lineSpacing(layout.lineSpacing)
                .compatKerning(CGFloat(settings.letterSpacing))
                .multilineTextAlignment(settings.textAlignment == .justify ? .leading : .leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(.horizontal, layout.horizontalInset)
                .padding(.top, 8)
                .id("\(chapterIndex)-\(pageIndex)")
                .transition(.opacity)
                .textSelection(.enabled)

            footer(total: pages.count)
                .padding(.horizontal, layout.horizontalInset)
                .padding(.bottom, 6)
        }
        .offset(x: dragOffset)
    }

    private func footer(total: Int) -> some View {
        HStack {
            Text(model.currentChapterTitle)
                .lineLimit(1)
            Spacer()
            Text("\(pageIndex + 1)/\(max(total, 1))")
        }
        .font(.system(size: 11))
        .foregroundStyle(settings.theme.secondaryColor.opacity(0.8))
    }

    // MARK: Interaction

    private func interactionLayer(size: CGSize) -> some View {
        Color.clear
            .contentShape(Rectangle())
            // One drag recognizer covers both gestures: a short press becomes a
            // tap targeted at its x position, a longer horizontal pull turns the
            // page. (SpatialTapGesture is iOS 16+, so it cannot be used here.)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard abs(value.translation.width) > 10 else { return }
                        isDragging = true
                        dragOffset = value.translation.width * 0.35
                    }
                    .onEnded { value in
                        let wasDragging = isDragging
                        isDragging = false
                        withAnimation(.easeOut(duration: 0.18)) { dragOffset = 0 }

                        let dx = value.translation.width
                        if abs(dx) > 50 {
                            advance(dx < 0 ? 1 : -1)
                        } else if !wasDragging, abs(value.translation.height) < 24 {
                            let ratio = value.location.x / max(size.width, 1)
                            if ratio < 0.28 {
                                advance(-1)
                            } else if ratio > 0.72 {
                                advance(1)
                            } else {
                                onTapCenter()
                            }
                        }
                    }
            )
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45)
                    .onEnded { _ in
                        // Long press is reserved for the system text selection UI.
                    }
            )
    }

    private func advance(_ direction: Int) {
        let target = pageIndex + direction
        if target >= 0, target < pages.count {
            pageIndex = target
            Haptics.tap()
            onPageChanged(chapterIndex, pageIndex, pages.count)
        } else if direction > 0 {
            // End of chapter — let the parent decide whether to move on.
            onPageChanged(chapterIndex, pages.count, pages.count)
            NotificationCenter.default.post(name: .textReaderRequestsNextChapter, object: nil)
        } else if direction < 0 {
            NotificationCenter.default.post(name: .textReaderRequestsPreviousChapter, object: nil)
        }
    }

    private func sync(pages newPages: [String], initial: Bool) {
        let wasEmpty = pages.isEmpty
        pages = newPages
        if initial, wasEmpty, let restored = model.initialTextPosition, restored.chapterIndex == chapterIndex {
            pageIndex = min(max(restored.pageIndex, 0), max(newPages.count - 1, 0))
        }
        pageIndex = min(pageIndex, max(newPages.count - 1, 0))
        onPageChanged(chapterIndex, pageIndex, newPages.count)
    }
}

extension Notification.Name {
    static let textReaderRequestsNextChapter = Notification.Name("textReaderRequestsNextChapter")
    static let textReaderRequestsPreviousChapter = Notification.Name("textReaderRequestsPreviousChapter")
}

// MARK: - Pagination engine

enum TextPagination {
    struct Layout {
        let size: CGSize
        let fontSize: Double
        let lineHeight: Double
        let letterSpacing: Double
        let paragraphSpacing: Double
        let fontName: String?
        let theme: ReaderTheme

        var font: UIFont {
            if let fontName, let custom = UIFont(name: fontName, size: fontSize) {
                return custom
            }
            return UIFont.systemFont(ofSize: fontSize)
        }

        var lineSpacing: CGFloat {
            max(0, font.lineHeight * (lineHeight - 1))
        }

        var horizontalInset: CGFloat {
            size.width > 500 ? 46 : 22
        }

        var paragraphGap: CGFloat {
            CGFloat(paragraphSpacing) * CGFloat(fontSize)
        }

        /// Height available for text, leaving room for the footer line.
        var contentHeight: CGFloat {
            max(size.height - 34, 120)
        }

        var contentWidth: CGFloat {
            max(size.width - horizontalInset * 2, 120)
        }
    }

    struct Result {
        let pages: [String]
    }

    /// Splits the chapter body into page strings that fit the available height.
    static func paginate(text: String, layout: Layout) -> Result {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return Result(pages: [""])
        }

        let attributes: [NSAttributedString.Key: Any] = [
            .font: layout.font,
            .kern: layout.letterSpacing,
        ]

        var pages: [String] = []
        var current = ""

        for paragraph in text.components(separatedBy: "\n") {
            let line = paragraph.isEmpty ? "" : paragraph
            let candidate = current.isEmpty ? line : (line.isEmpty ? current + "\n" : current + "\n" + line)

            if fits(candidate, attributes: attributes, layout: layout) {
                current = candidate
                continue
            }

            // The paragraph (or this page so far) overflows.
            if !current.isEmpty {
                pages.append(current)
                current = ""
            }
            if line.isEmpty { continue }

            if fits(line, attributes: attributes, layout: layout) {
                current = line
            } else {
                let pieces = splitLongParagraph(line, attributes: attributes, layout: layout)
                pages.append(contentsOf: pieces.dropLast())
                current = pieces.last ?? ""
            }
        }

        if !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            pages.append(current)
        }
        return Result(pages: pages.isEmpty ? [""] : pages)
    }

    private static func fits(_ text: String, attributes: [NSAttributedString.Key: Any], layout: Layout) -> Bool {
        height(of: text, attributes: attributes, layout: layout) <= layout.contentHeight
    }

    private static func height(of text: String, attributes: [NSAttributedString.Key: Any], layout: Layout) -> CGFloat {
        let attributed = NSMutableAttributedString(string: text, attributes: attributes)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = layout.lineSpacing
        paragraphStyle.lineBreakMode = .byWordWrapping
        attributed.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: attributed.length))

        let bounding = attributed.boundingRect(
            with: CGSize(width: layout.contentWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            context: nil
        )
        return ceil(bounding.height)
    }

    /// Splits a single paragraph that is taller than one page.
    private static func splitLongParagraph(
        _ paragraph: String,
        attributes: [NSAttributedString.Key: Any],
        layout: Layout
    ) -> [String] {
        let characters = Array(paragraph)
        var results: [String] = []
        var start = 0

        while start < characters.count {
            var low = start + 1
            var high = characters.count
            var best = min(start + 1, characters.count)
            while low <= high {
                let mid = (low + high) / 2
                let slice = String(characters[start ..< min(mid, characters.count)])
                if fits(slice, attributes: attributes, layout: layout) {
                    best = mid
                    low = mid + 1
                } else {
                    high = mid - 1
                }
            }

            var cut = min(best, characters.count)
            // Prefer a break at punctuation or whitespace inside the last 24 characters.
            let window = max(start + 1, cut - 24)
            var probe = cut
            while probe > window {
                let ch = characters[probe - 1]
                if ch == "\n" || "。！？；，、 ".contains(ch) {
                    cut = probe
                    break
                }
                probe -= 1
            }
            if cut <= start { cut = min(start + 1, characters.count) }
            results.append(String(characters[start ..< cut]))
            start = cut
        }
        return results.isEmpty ? [""] : results
    }
}