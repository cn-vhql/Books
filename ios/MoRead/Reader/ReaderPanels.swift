import ReadiumShared
import SwiftUI

// MARK: - Table of contents

struct TableOfContentsSheet: View {
    @ObservedObject var model: ReaderViewModel
    let theme: ReaderTheme
    let onSelect: (ReaderChapter) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var reversed = false

    private var chapters: [ReaderChapter] {
        reversed ? Array(model.chapters.reversed()) : model.chapters
    }

    var body: some View {
        CompatNavigationStack {
            Group {
                if model.chapters.isEmpty {
                    EmptyStateView(systemName: "list.bullet", title: "暂无目录", message: "这本书没有可用的章节信息")
                } else {
                    List {
                        ForEach(chapters) { chapter in
                            Button {
                                onSelect(chapter)
                            } label: {
                                HStack(spacing: 10) {
                                    if chapter.level > 0 {
                                        Rectangle()
                                            .fill(Color.clear)
                                            .frame(width: CGFloat(chapter.level) * 12)
                                    }
                                    Text(chapter.title)
                                        .font(.system(size: chapter.level == 0 ? 15 : 13.5))
                                        .foregroundStyle(.primary)
                                        .lineLimit(2)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 3)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listStyle(.plain)
                    .tint(.primary)
                }
            }
            .navigationTitle("目录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        reversed.toggle()
                    } label: {
                        Image(systemName: reversed ? "arrow.up" : "arrow.down")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

// MARK: - Reading settings

struct ReaderSettingsSheet: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var settings: Binding<ReadingSettings> { $store.settings }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("阅读设置")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("完成") { dismiss() }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.brand)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 6)

            ScrollView {
                VStack(spacing: 22) {
                    // Theme
                    settingsRow(title: "背景") {
                        HStack(spacing: 12) {
                            ForEach(ReaderTheme.allCases) { theme in
                                Button {
                                    settings.wrappedValue.theme = theme
                                    Haptics.select()
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(theme.backgroundColor)
                                            .frame(width: 40, height: 40)
                                            .overlay(Circle().stroke(Color.black.opacity(0.08), lineWidth: 0.5))
                                        Circle()
                                            .stroke(settings.wrappedValue.theme == theme ? Color.brand : Color.clear, lineWidth: 2)
                                            .frame(width: 46, height: 46)
                                        if settings.wrappedValue.theme == theme {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 13, weight: .bold))
                                                .foregroundStyle(theme.textColor)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                            Spacer()
                        }
                    }

                    // Font size
                    settingsRow(title: "字号", trailing: "\(Int(settings.wrappedValue.fontSize))") {
                        HStack(spacing: 10) {
                            Text("A")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                            Button {
                                stepFontSize(-1)
                            } label: {
                                Image(systemName: "minus")
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(Color(.secondarySystemBackground)))
                            }
                            .buttonStyle(.plain)

                            Slider(value: settings.fontSize, in: 14 ... 32, step: 1)
                                .tint(Color.brand)

                            Button {
                                stepFontSize(1)
                            } label: {
                                Image(systemName: "plus")
                                    .frame(width: 34, height: 34)
                                    .background(Circle().fill(Color(.secondarySystemBackground)))
                            }
                            .buttonStyle(.plain)
                            Text("A")
                                .font(.system(size: 20))
                                .foregroundStyle(.secondary)
                        }
                    }

                    // Line spacing
                    settingsRow(title: "行距", trailing: String(format: "%.2f", settings.wrappedValue.lineHeight)) {
                        HStack(spacing: 8) {
                            ForEach([1.3, 1.5, 1.75, 2.0, 2.3], id: \.self) { value in
                                Button {
                                    settings.wrappedValue.lineHeight = value
                                } label: {
                                    Text(String(format: "%.2f", value))
                                        .font(.system(size: 12, weight: settings.wrappedValue.lineHeight == value ? .semibold : .regular))
                                        .foregroundStyle(settings.wrappedValue.lineHeight == value ? .white : Color.primary.opacity(0.7))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 32)
                                        .background(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .fill(settings.wrappedValue.lineHeight == value ? Color.brand : Color(.secondarySystemBackground))
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // Font family
                    settingsRow(title: "字体") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(FontChoice.all) { choice in
                                    Button {
                                        settings.wrappedValue.fontFamilyKey = choice.key
                                    } label: {
                                        Text(choice.title)
                                            .font(.system(size: 13, weight: settings.wrappedValue.fontFamilyKey == choice.key ? .semibold : .regular))
                                            .foregroundStyle(settings.wrappedValue.fontFamilyKey == choice.key ? Color.brand : Color.primary.opacity(0.7))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(
                                                Capsule().fill(settings.wrappedValue.fontFamilyKey == choice.key ? Color.brandSoft : Color(.secondarySystemBackground))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Alignment + spacing
                    settingsRow(title: "排版") {
                        HStack(spacing: 8) {
                            ForEach(TextAlignOption.allCases) { option in
                                segmentButton(option.title, isOn: settings.wrappedValue.textAlignment == option) {
                                    settings.wrappedValue.textAlignment = option
                                }
                            }
                            Spacer()
                            Text("段距 \(String(format: "%.1f", settings.wrappedValue.paragraphSpacing))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }

                    settingsRow(title: "翻页") {
                        HStack(spacing: 8) {
                            ForEach(PageTurnStyle.allCases) { style in
                                segmentButton(style.title, isOn: settings.wrappedValue.pageTurnStyle == style) {
                                    settings.wrappedValue.pageTurnStyle = style
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
        }
    }

    private func settingsRow<Content: View>(title: String, trailing: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
            content()
        }
    }

    private func segmentButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? .white : Color.primary.opacity(0.7))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isOn ? Color.brand : Color(.secondarySystemBackground))
                )
        }
        .buttonStyle(.plain)
    }

    private func stepFontSize(_ delta: Double) {
        let sizes = ReadingSettings.defaultFontSizes
        let current = store.settings.fontSize
        if delta > 0 {
            if let next = sizes.first(where: { $0 > current }) {
                store.settings.fontSize = next
            }
        } else {
            if let previous = sizes.last(where: { $0 < current }) {
                store.settings.fontSize = previous
            }
        }
        Haptics.select()
    }
}

// MARK: - Notes panel

struct NotesPanelSheet: View {
    @ObservedObject var model: ReaderViewModel
    let theme: ReaderTheme

    @Environment(\.dismiss) private var dismiss
    @State private var selectedNote: NoteRecord?


    var body: some View {
        CompatNavigationStack {
            Group {
                if model.notes.isEmpty {
                    EmptyStateView(
                        systemName: "character.book.closed",
                        title: "还没有笔记",
                        message: "阅读时长按选中文字即可划线或写下想法"
                    )
                } else {
                    List {
                        ForEach(model.notes) { note in
                            Button {
                                selectedNote = note
                            } label: {
                                noteRow(note)
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await model.deleteNote(note) }
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("笔记 · \(model.notes.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(item: $selectedNote) { note in
                HighlightDetailSheet(
                    record: note,
                    theme: theme,
                    onDelete: {
                        Task { await model.deleteNote(note) }
                        selectedNote = nil
                    },
                    onSaveNote: { body in
                        Task { await model.updateNoteBody(note, body: body) }
                    }
                )
                .sheetDetents([.height(340), .large])
            }
        }
    }

    private func noteRow(_ note: NoteRecord) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color(hex: note.hexColor ?? HighlightColor.yellow.hex))
                    .frame(width: 8, height: 8)
                Text(note.chapter)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let time = RelativeTime.text(fromJSONDate: note.date) {
                    Text(time)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Rectangle()
                    .fill(Color(hex: note.hexColor ?? HighlightColor.yellow.hex).opacity(0.55))
                    .frame(width: 2.5)
                Text(note.text.condensedWhitespace)
                    .font(.system(size: 13.5))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(3)
            }
            if !note.notes.isEmpty {
                Text(note.notes)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .padding(.leading, 10)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

// MARK: - Bookmarks panel

struct BookmarksPanelSheet: View {
    @ObservedObject var model: ReaderViewModel
    let theme: ReaderTheme

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CompatNavigationStack {
            Group {
                if model.bookmarks.isEmpty {
                    EmptyStateView(systemName: "bookmark", title: "还没有书签", message: "点击右上角书签按钮即可标记当前位置")
                } else {
                    List {
                        ForEach(model.bookmarks) { bookmark in
                            Button {
                                if let locator = model.locator(fromStorage: bookmark.cfi) {
                                    model.pendingChapterLocator = locator
                                }
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(bookmark.label.isEmpty ? "书签" : bookmark.label)
                                        .font(.system(size: 14, weight: .medium))
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(bookmark.chapter)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(progressText(bookmark.percentage))
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) {
                                    Task { await model.deleteBookmark(bookmark) }
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书签 · \(model.bookmarks.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func progressText(_ raw: String) -> String {
        let value = (Double(raw) ?? 0) * 100
        return String(format: "%.1f%%", value)
    }
}

// MARK: - Selection actions

struct SelectionActionSheet: View {
    enum Choice {
        case highlight(HighlightColor)
        case note
        case copy
    }

    let theme: ReaderTheme
    let text: String
    let onSelect: (Choice) -> Void
    let onDismiss: () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Text(text.condensedWhitespace)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 18)

            HStack(spacing: 14) {
                ForEach(HighlightColor.allCases) { color in
                    Button {
                        onSelect(.highlight(color))
                        dismiss()
                    } label: {
                        Circle()
                            .fill(Color(hex: color.hex))
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(Color.black.opacity(0.1), lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                }
                Divider().frame(height: 24)
                Button {
                    onSelect(.note)
                    dismiss()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                Button {
                    onSelect(.copy)
                    dismiss()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 17))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 8)
        }
        .onDisappear { onDismiss() }
    }
}

// MARK: - Note editor

struct NoteEditorSheet: View {
    let draft: NoteDraft
    let theme: ReaderTheme
    let onSave: (String, HighlightColor) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var noteText: String
    @State private var color: HighlightColor

    init(draft: NoteDraft, theme: ReaderTheme, onSave: @escaping (String, HighlightColor) -> Void) {
        self.draft = draft
        self.theme = theme
        self.onSave = onSave
        _noteText = State(initialValue: draft.existingBody)
        _color = State(initialValue: draft.color)
    }

    var body: some View {
        CompatNavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    Rectangle()
                        .fill(Color(hex: color.hex))
                        .frame(width: 3)
                    Text(draft.quotedText.condensedWhitespace)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                }
                .padding(.horizontal, 18)

                TextEditor(text: $noteText)
                    .font(.system(size: 15))
                    .compatScrollContentBackgroundHidden()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 140)
                    .overlay(alignment: .topLeading) {
                        if noteText.isEmpty {
                            Text("写下你的想法…")
                                .font(.system(size: 15))
                                .foregroundStyle(.tertiary)
                                .padding(.horizontal, 19)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }

                HStack(spacing: 14) {
                    ForEach(HighlightColor.allCases) { option in
                        Button {
                            color = option
                        } label: {
                            Circle()
                                .fill(Color(hex: option.hex))
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .stroke(color == option ? Color.brand : Color.black.opacity(0.08), lineWidth: color == option ? 2 : 0.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(.horizontal, 18)
                Spacer()
            }
            .navigationTitle("写想法")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        onSave(noteText, color)
                        dismiss()
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.brand)
                }
            }
        }
    }
}

// MARK: - Highlight detail

struct HighlightDetailSheet: View {
    let record: NoteRecord
    let theme: ReaderTheme
    let onDelete: () -> Void
    let onSaveNote: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var draft: String

    init(record: NoteRecord, theme: ReaderTheme, onDelete: @escaping () -> Void, onSaveNote: @escaping (String) -> Void) {
        self.record = record
        self.theme = theme
        self.onDelete = onDelete
        self.onSaveNote = onSaveNote
        _draft = State(initialValue: record.notes)
    }

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(hex: record.hexColor ?? HighlightColor.yellow.hex))
                            .frame(width: 8, height: 8)
                        Text(record.chapter)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let time = RelativeTime.text(fromJSONDate: record.date) {
                            Text(time)
                                .font(.system(size: 10))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Text(record.text)
                        .font(.system(size: 15))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(hex: record.hexColor ?? HighlightColor.yellow.hex).opacity(0.35))
                        )

                    if editing {
                        TextEditor(text: $draft)
                            .font(.system(size: 14))
                            .frame(minHeight: 100)
                            .padding(8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color(.secondarySystemBackground))
                            )
                    } else if record.notes.isEmpty {
                        Button {
                            editing = true
                        } label: {
                            Label("添加想法", systemImage: "square.and.pencil")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.brand)
                        }
                    } else {
                        Text(record.notes)
                            .font(.system(size: 14))
                            .foregroundStyle(.primary.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
            .navigationTitle("划线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .destructive) {
                        onDelete()
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if editing {
                        Button("保存") {
                            onSaveNote(draft)
                            editing = false
                        }
                        .font(.body.weight(.semibold))
                    } else {
                        Button("完成") { dismiss() }
                    }
                }
            }
        }
    }
}
