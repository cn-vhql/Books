import ReadiumShared
import SwiftUI

/// The full-screen reading experience.
struct ReaderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: ReaderViewModel

    @State private var showChrome = false
    @State private var showTOC = false
    @State private var showSettings = false
    @State private var showNotes = false
    @State private var showBookmarks = false
    @State private var showScrubber = false
    @State private var scrubValue: Double = 0
    @State private var pendingSelection: (locator: Locator, text: String)?
    @State private var showSelectionSheet = false
    @State private var noteEditor: NoteDraft?
    @State private var activeHighlight: HighlightHit?
    @State private var textChapter = 0
    @State private var toast: String?
    /// Filled when the navigator has been mounted for a while without ever
    /// reporting a reading position. The reader then shows what it knows
    /// instead of an unexplained blank page.
    @State private var blankDiagnostic: String?

    init(book: LibraryBook, store: AppStore) {
        _model = StateObject(wrappedValue: ReaderViewModel(book: book, store: store))
    }

    private var theme: ReaderTheme { store.settings.theme }

    var body: some View {
        ZStack {
            theme.backgroundColor.ignoresSafeArea()

            content
                .ignoresSafeArea(edges: .all)

            if showChrome {
                chrome
                    .transition(.opacity)
            }

            if let blankDiagnostic {
                Text(blankDiagnostic)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
                    .padding(12)
                    .background(Color.white.opacity(0.92))
                    .padding(.horizontal, 16)
            }

            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .padding(.bottom, 120)
                    Spacer()
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
        }
        .compatStatusBarHidden(!showChrome)
        .task {
            await model.load()
            textChapter = model.initialTextPosition?.chapterIndex ?? 0
            await watchForBlankPage()
        }
        .onDisappear { model.flushProgress() }
        .onReceive(NotificationCenter.default.publisher(for: .textReaderRequestsNextChapter)) { _ in
            advanceTextChapter(by: 1)
        }
        .onReceive(NotificationCenter.default.publisher(for: .textReaderRequestsPreviousChapter)) { _ in
            advanceTextChapter(by: -1)
        }
        .sheet(isPresented: $showTOC) {
            TableOfContentsSheet(model: model, theme: theme) { chapter in
                Task { await model.goToChapter(chapter) }
                if model.publication == nil {
                    textChapter = chapter.index
                }
                showTOC = false
            }
        }
        .sheet(isPresented: $showSettings) {
            ReaderSettingsSheet(store: store)
                .sheetDetents([.height(430), .large])
        }
        .sheet(isPresented: $showNotes) {
            NotesPanelSheet(model: model, theme: theme)
                .sheetDetents([.medium, .large])
        }
        .sheet(isPresented: $showBookmarks) {
            BookmarksPanelSheet(model: model, theme: theme)
                .sheetDetents([.medium, .large])
        }
        .sheet(isPresented: $showSelectionSheet) {
            if let selection = pendingSelection {
                SelectionActionSheet(theme: theme, text: selection.text) { action in
                    handleSelectionAction(action, locator: selection.locator, text: selection.text)
                } onDismiss: {
                    pendingSelection = nil
                }
                .sheetDetents([.height(180)])
            }
        }
        .sheet(item: $noteEditor) { draft in
            NoteEditorSheet(draft: draft, theme: theme) { body, color in
                Task {
                    await model.addNote(
                        text: draft.quotedText,
                        locator: draft.locator,
                        color: color,
                        note: body,
                        chapterTitle: draft.chapterTitle
                    )
                    store.settings.lastHighlightColor = color
                }
            }
        }
        .sheet(item: $activeHighlight) { hit in
            HighlightDetailSheet(
                record: hit.record,
                theme: theme,
                onDelete: { Task { await model.deleteNote(hit.record) } },
                onSaveNote: { body in
                    Task { await model.updateNoteBody(hit.record, body: body) }
                }
            )
            .sheetDetents([.height(320), .large])
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if model.isLoading {
            ProgressView()
                .tint(theme.secondaryColor)
        } else if let error = model.loadError {
            ErrorStateView(message: error, theme: theme) { dismiss() }
        } else if let navigator = model.navigator, model.publication != nil {
            PublicationNavigatorHost(
                navigator: navigator,
                onTapCenter: toggleChrome,
                onSelectionAction: { action, locator, text in
                    switch action {
                    case let .highlight(color):
                        Task {
                            await model.addNote(
                                text: text,
                                locator: locator,
                                color: color,
                                note: "",
                                chapterTitle: model.currentChapterTitle
                            )
                            store.settings.lastHighlightColor = color
                            showToast("已划线")
                        }
                    case .note:
                        pendingSelection = (locator, text)
                        noteEditor = NoteDraft(
                            locator: locator,
                            quotedText: text,
                            chapterTitle: model.currentChapterTitle,
                            existingBody: "",
                            color: store.settings.lastHighlightColor
                        )
                    }
                },
                onHighlightTap: { record, rect in
                    activeHighlight = HighlightHit(record: record, rect: rect)
                }
            )
            .ignoresSafeArea()
        } else if model.textBook != nil {
            TextReaderView(
                model: model,
                store: store,
                onTapCenter: toggleChrome,
                chapterIndex: textChapter,
                onPageChanged: { chapter, page, total in
                    model.handleTextPosition(
                        chapterIndex: chapter,
                        pageIndex: page,
                        totalPagesInChapter: total,
                        progression: textProgression(chapter: chapter, page: page, total: total)
                    )
                }
            )
        } else {
            // Never leave the page completely blank: if none of the branches
            // above applies (for example a publication whose layout produced no
            // renderable view), the reader would show an empty background with
            // no way back to the shelf.
            ErrorStateView(message: "这本内容无法显示，请尝试重新下载。", theme: theme) { dismiss() }
        }
    }

    /// Turns a silent blank page into something the user can report.
    ///
    /// The Readium navigator reports a location as soon as the web view laid
    /// out the content. If that never happens the page stays blank with no
    /// hint at all, so after a grace period we surface the state we do know.
    private func watchForBlankPage() async {
        // Covers every path that ends in a white page: a publication that never
        // opened, a navigator that never mounted, and a web view that mounted
        // but stayed transparent. All of them look identical to the reader.
        guard model.textBook == nil else { return }
        if model.contentReady { return }
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        guard !Task.isCancelled, model.contentReady == false, model.textBook == nil else { return }

        let fileExists = FileManager.default.fileExists(atPath: model.fileURL.path)
        let size = (try? FileManager.default.attributesOfItem(atPath: model.fileURL.path)[.size] as? Int) ?? 0
        let snapshot = model.navigator?.debugSnapshot() ?? "无 navigator"
        blankDiagnostic = """
        阅读器未渲染内容
        isLoading=\(model.isLoading) ready=\(model.contentReady) err=\(model.loadError ?? "-")
        文件 \(model.book.fileExtension) \(size)B 存在=\(fileExists)
        位置 \(model.totalPositions) 章节 \(model.chapters.count)
        \(snapshot)
        """
    }

    private func textProgression(chapter: Int, page: Int, total: Int) -> Double {
        guard let book = model.textBook, !book.chapters.isEmpty else { return 0 }
        let chapterCount = book.chapters.count
        let withinChapter = total > 0 ? Double(page) / Double(total) : 0
        return min(max((Double(chapter) + withinChapter) / Double(chapterCount), 0), 1)
    }

    private func advanceTextChapter(by delta: Int) {
        guard let book = model.textBook else { return }
        let target = textChapter + delta
        guard target >= 0, target < book.chapters.count else {
            showToast(delta > 0 ? "已经是最后一章" : "已经是第一章")
            return
        }
        textChapter = target
        model.handleTextPosition(chapterIndex: target, pageIndex: 0, totalPagesInChapter: 1, progression: textProgression(chapter: target, page: 0, total: 1))
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            topBar
            Spacer()
            bottomBar
        }
        .background(
            VStack(spacing: 0) {
                LinearGradient(colors: [theme.chromeColor.opacity(0.98), theme.chromeColor.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 140)
                Spacer()
                LinearGradient(colors: [theme.chromeColor.opacity(0), theme.chromeColor.opacity(0.98)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 220)
            }
            .ignoresSafeArea()
        )
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button {
                model.flushProgress()
                dismiss()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(model.book.name)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                Text(model.currentChapterTitle.isEmpty ? model.book.author : model.currentChapterTitle)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(1)
            }
            Spacer()
            Button {
                model.bookmarkRequestID += 1
                showToast("已添加书签")
            } label: {
                Image(systemName: "bookmark")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.top, 8)
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            // Progress row
            HStack(spacing: 12) {
                Text(progressText)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryColor)
                    .monospacedDigit()
                    .frame(width: 54, alignment: .leading)

                Slider(
                    value: Binding(
                        get: { showScrubber ? scrubValue : model.currentProgression },
                        set: { newValue in
                            showScrubber = true
                            scrubValue = newValue
                        }
                    ),
                    in: 0 ... 1,
                    onEditingChanged: { editing in
                        if editing {
                            model.isScrubbing = true
                        } else {
                            model.isScrubbing = false
                            let target = scrubValue
                            showScrubber = false
                            if model.publication != nil {
                                model.goToProgression(target)
                            } else if let book = model.textBook, !book.chapters.isEmpty {
                                let chapter = min(Int(target * Double(book.chapters.count)), book.chapters.count - 1)
                                textChapter = chapter
                            }
                        }
                    }
                )
                .tint(Color.brand)

                Text(model.currentChapterTitle.isEmpty ? "" : "")
                    .hidden()
            }
            .padding(.horizontal, 18)

            // Action row
            HStack(alignment: .center) {
                actionButton("list.bullet", "目录") { showTOC = true }
                actionButton("character.book.closed", "笔记", badge: model.notes.count) { showNotes = true }
                actionButton("bookmark.fill", "书签", badge: model.bookmarks.count) { showBookmarks = true }
                actionButton("textformat.size", "字号") { showSettings = true }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .padding(.bottom, 8)
    }

    private func actionButton(_ icon: String, _ title: String, badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: icon)
                        .font(.system(size: 19, weight: .regular))
                        .frame(width: 30, height: 26)
                    if badge > 0 {
                        Text("\(badge)")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.brand))
                            .offset(x: 10, y: -4)
                    }
                }
                Text(title)
                    .font(.system(size: 10))
            }
            .foregroundStyle(theme.textColor)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }

    private var progressText: String {
        let value = showScrubber ? scrubValue : model.currentProgression
        let percent = value * 100
        return percent < 0.05 ? "0.0%" : String(format: "%.1f%%", percent)
    }

    // MARK: Actions

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showChrome.toggle()
        }
        Haptics.tap()
    }

    private func handleSelectionAction(_ action: SelectionActionSheet.Choice, locator: Locator, text: String) {
        showSelectionSheet = false
        pendingSelection = nil
        switch action {
        case let .highlight(color):
            Task {
                await model.addNote(text: text, locator: locator, color: color, note: "", chapterTitle: model.currentChapterTitle)
                store.settings.lastHighlightColor = color
                showToast("已划线")
            }
        case .note:
            noteEditor = NoteDraft(
                locator: locator,
                quotedText: text,
                chapterTitle: model.currentChapterTitle,
                existingBody: "",
                color: store.settings.lastHighlightColor
            )
        case .copy:
            UIPasteboard.general.string = text
            showToast("已复制")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }
}

// MARK: - Note draft

/// A tapped highlight plus its on-screen frame, adapted for `.sheet(item:)`.
struct HighlightHit: Identifiable {
    let id = UUID()
    let record: NoteRecord
    let rect: CGRect?
}

struct NoteDraft: Identifiable {
    let id = UUID()
    let locator: Locator?
    let quotedText: String
    let chapterTitle: String
    let existingBody: String
    let color: HighlightColor
}

// MARK: - Error state

private struct ErrorStateView: View {
    let message: String
    let theme: ReaderTheme
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(theme.secondaryColor)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(theme.textColor)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("返回书架", action: onClose)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.brand)
        }
    }
}
