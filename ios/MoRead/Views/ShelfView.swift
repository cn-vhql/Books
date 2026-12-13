import SwiftUI

// MARK: - Root

struct RootView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Group {
            if store.isLoggedIn {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .tint(Color.brand)
    }
}

// MARK: - Tabs

struct MainTabView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selection: Tab = .shelf

    enum Tab: Hashable {
        case shelf, discover, notes, profile
    }

    var body: some View {
        TabView(selection: $selection) {
            ShelfView()
                .tabItem {
                    Label("书架", systemImage: selection == .shelf ? "book.fill" : "book")
                        .environment(\.symbolVariants, .none)
                }
                .tag(Tab.shelf)

            DiscoverView()
                .tabItem {
                    Label("发现", systemImage: "safari")
                        .environment(\.symbolVariants, .none)
                }
                .tag(Tab.discover)

            AllNotesView()
                .tabItem {
                    Label("笔记", systemImage: "note.text")
                        .environment(\.symbolVariants, .none)
                }
                .tag(Tab.notes)

            ProfileView()
                .tabItem {
                    Label("我的", systemImage: "person")
                        .environment(\.symbolVariants, .none)
                }
                .tag(Tab.profile)
        }
        .onAppear(perform: styleTabBar)
        .task {
            if store.books.isEmpty {
                await store.reloadLibrary()
            }
            await store.refreshRecords()
        }
    }

    private func styleTabBar() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = UIColor.systemBackground
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

// MARK: - Shelf

struct ShelfView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedBook: LibraryBook?
    @State private var detailBook: LibraryBook?
    /// Set when the user taps 阅读 inside the detail sheet. The reader is only
    /// presented once the sheet has actually finished dismissing: flipping the
    /// sheet item to nil and presenting a full screen cover in the same run
    /// loop makes SwiftUI race the two transitions, which can leave an empty
    /// sheet on screen and never show the reader.
    @State private var pendingOpenBook: LibraryBook?
    @State private var query = ""
    @State private var showFilter = false
    @FocusState private var searchFocused: Bool

    /// Shelf geometry. `.adaptive` already derives the column count from the
    /// available width, so no GeometryReader (and no zero-height trap) is
    /// needed. 92pt is the reference reader's minimum cover width; the gutter
    /// stays at 16 to line up with `SectionHeader`.
    private static let gridPadding: CGFloat = 16
    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 180), spacing: 16, alignment: .top)]

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 20, pinnedViews: []) {
                    if !store.tags.isEmpty {
                        tagRow
                    }

                    if let book = store.continueReadingBook {
                        continueCard(book)
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(
                            title: store.selectedTag.isEmpty ? "全部书籍" : store.selectedTag,
                            subtitle: "\(store.books.count) 本"
                        )

                        if store.books.isEmpty, store.isLoadingLibrary {
                            skeletonGrid
                        } else if store.books.isEmpty {
                            EmptyStateView(
                                systemName: "books.vertical",
                                title: store.searchText.isEmpty ? "书架还是空的" : "没有找到匹配的书籍",
                                message: store.libraryError,
                                actionTitle: "重新加载"
                            ) {
                                Task { await store.reloadLibrary() }
                            }
                            .frame(height: 320)
                        } else {
                            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                                ForEach(store.books) { book in
                                    Button {
                                        detailBook = book
                                    } label: {
                                        BookGridCell(book: book, progress: store.progress(for: book.key), cover: store.localCover(for: book))
                                    }
                                    .buttonStyle(.plain)
                                    .onAppear {
                                        if book.key == store.books.last?.key {
                                            Task { await store.loadNextPage() }
                                        }
                                    }
                                    .task { await store.cacheCover(for: book) }
                                }
                            }
                            .padding(.horizontal, Self.gridPadding)

                            if store.isLoadingLibrary {
                                HStack {
                                    Spacer()
                                    ProgressView().padding(.vertical, 12)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("书架")
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索书名或作者"
            )
            .onSubmit(of: .search) {
                Task { await store.search(query) }
            }
            .onChange(of: query) { newValue in
                if newValue.isEmpty {
                    Task { await store.search("") }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("刷新书架") {
                            Task { await store.reloadLibrary() }
                        }
                        Button("按书名排序") { Task { await reload(sort: "name") } }
                        Button("按入库时间排序") { Task { await reload(sort: "id") } }
                        Button("按文件大小排序") { Task { await reload(sort: "size") } }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .refreshable { await store.reloadLibrary() }
            .sheet(item: $detailBook, onDismiss: openPendingBook) { book in
                BookDetailSheet(book: book) {
                    pendingOpenBook = book
                    detailBook = nil
                }
            }
            .fullScreenCover(item: $selectedBook) { book in
                ReaderView(book: book, store: store)
                    .environmentObject(store)
            }
        }
    }

    private func openPendingBook() {
        guard let book = pendingOpenBook else { return }
        pendingOpenBook = nil
        selectedBook = book
    }

    private func reload(sort: String) async {
        await store.reloadLibrary()
    }

    private var tagRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "全部", isSelected: store.selectedTag.isEmpty) {
                    Task { await store.filter(by: "") }
                }
                ForEach(store.tags) { tag in
                    FilterChip(title: "\(tag.name) \(tag.count)", isSelected: store.selectedTag == tag.name) {
                        Task { await store.filter(by: tag.name) }
                    }
                }
            }
            .padding(.horizontal, Self.gridPadding)
        }
    }

    private func continueCard(_ book: LibraryBook) -> some View {
        Button {
            selectedBook = book
        } label: {
            HStack(spacing: 14) {
                BookCoverView(book: book, localImage: store.localCover(for: book))
                    .frame(width: 54)
                VStack(alignment: .leading, spacing: 6) {
                    Text("继续阅读")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.brandSoft))
                    Text(book.name)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    ThinProgressBar(progress: store.progress(for: book.key))
                    Text("已读 \(Int(store.progress(for: book.key) * 100))%")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Color.brand.opacity(0.85))
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .padding(.horizontal, Self.gridPadding)
        }
        .buttonStyle(.plain)
    }

    private var skeletonGrid: some View {
        LazyVGrid(columns: columns, spacing: 20) {
            ForEach(0 ..< 6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(.tertiarySystemFill))
                        .aspectRatio(0.69, contentMode: .fit)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(.tertiarySystemFill))
                        .frame(height: 10)
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color(.tertiarySystemFill))
                        .frame(width: 50, height: 8)
                }
            }
        }
        .padding(.horizontal, Self.gridPadding)
        .redacted(reason: .placeholder)
    }
}

// MARK: - Book grid cell

struct BookGridCell: View {
    let book: LibraryBook
    var progress: Double
    var cover: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BookCoverView(book: book, localImage: cover)
                .frame(maxWidth: 180)
                .frame(maxWidth: .infinity)

            Text(book.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .foregroundStyle(.primary)
                .padding(.top, 10)

            Text(book.author.isEmpty ? "未知作者" : book.author)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 3)

            ThinProgressBar(progress: progress)
                .padding(.top, 12)

            Text(progress > 0.001 ? "已读 \(Int((progress * 100).rounded()))%" : "未开始")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.top, 7)
        }
    }
}

// MARK: - Discover

struct DiscoverView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedBook: LibraryBook?
    @State private var detailBook: LibraryBook?
    @State private var pendingOpenBook: LibraryBook?

    private var recent: [LibraryBook] {
        Array(store.books.prefix(8))
    }

    private struct BookGroup: Identifiable {
        let title: String
        let books: [LibraryBook]
        var id: String { title }
    }

    private var grouped: [BookGroup] {
        let dict = Dictionary(grouping: store.books) { book -> String in
            if let first = book.tagList.first { return first }
            if book.series?.isEmpty == false { return book.series ?? "系列" }
            return book.fileExtension.uppercased()
        }
        return dict
            .map { BookGroup(title: $0.key, books: $0.value) }
            .sorted { $0.title < $1.title }
    }

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let book = store.continueReadingBook {
                        continueBanner(book)
                    }

                    if !recent.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "最近入库", subtitle: "按入库时间排序")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 14) {
                                    ForEach(recent) { book in
                                        Button {
                                            detailBook = book
                                        } label: {
                                            VStack(alignment: .leading, spacing: 6) {
                                                BookCoverView(book: book, localImage: store.localCover(for: book))
                                                    .frame(width: 92)
                                                Text(book.name)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(2)
                                                    .frame(width: 92, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .task { await store.cacheCover(for: book) }
                                    }
                                }
                                .padding(.horizontal, 16)
                            }
                        }
                    }

                    ForEach(grouped, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeader(title: group.title, subtitle: "\(group.books.count) 本")
                            VStack(spacing: 0) {
                                ForEach(group.books.prefix(4)) { book in
                                    Button {
                                        detailBook = book
                                    } label: {
                                        HStack(spacing: 12) {
                                            BookCoverView(book: book, localImage: store.localCover(for: book))
                                                .frame(width: 38)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(book.name)
                                                    .font(.system(size: 14, weight: .medium))
                                                    .lineLimit(1)
                                                Text(book.author.isEmpty ? book.fileExtension.uppercased() : book.author)
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Text("\(Int(store.progress(for: book.key) * 100))%")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.tertiary)
                                                .monospacedDigit()
                                        }
                                        .padding(.vertical, 7)
                                        .padding(.horizontal, 16)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if store.books.isEmpty, !store.isLoadingLibrary {
                        EmptyStateView(systemName: "sparkles", title: "还没有可以发现的书籍", message: "先在书架上刷新你的书库")
                            .frame(height: 300)
                    }
                }
                .padding(.bottom, 30)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("发现")
            .refreshable { await store.reloadLibrary() }
            .sheet(item: $detailBook, onDismiss: openPendingBook) { book in
                BookDetailSheet(book: book) {
                    pendingOpenBook = book
                    detailBook = nil
                }
            }
            .fullScreenCover(item: $selectedBook) { book in
                ReaderView(book: book, store: store)
                    .environmentObject(store)
            }
        }
    }

    private func openPendingBook() {
        guard let book = pendingOpenBook else { return }
        pendingOpenBook = nil
        selectedBook = book
    }

    private func continueBanner(_ book: LibraryBook) -> some View {
        Button {
            selectedBook = book
        } label: {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.brand.opacity(0.9), Color.brand.opacity(0.55)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(height: 132)
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("今日继续")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                        Text(book.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text("已读 \(Int(store.progress(for: book.key) * 100))% · 加油")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                    Image(systemName: "chevron.right.circle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.9))
                }
                .padding(16)
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - All notes

struct AllNotesView: View {
    @EnvironmentObject private var store: AppStore
    @State private var mode: Mode = .notes
    @State private var selectedBook: LibraryBook?

    enum Mode: String, CaseIterable, Identifiable {
        case notes = "划线想法"
        case bookmarks = "书签"
        case stats = "统计"

        var id: String { rawValue }
    }

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $mode) {
                    ForEach(Mode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

                switch mode {
                case .notes: notesList
                case .bookmarks: bookmarksList
                case .stats: statsView
                }
            }
            .navigationTitle("笔记")
            .navigationBarTitleDisplayMode(.large)
            .background(Color(.systemGroupedBackground))
            .refreshable { await store.refreshRecords() }
            .task { await store.refreshRecords() }
            .fullScreenCover(item: $selectedBook) { book in
                ReaderView(book: book, store: store)
                    .environmentObject(store)
            }
        }
    }

    private var notesList: some View {
        Group {
            if store.notes.isEmpty {
                EmptyStateView(systemName: "quote.bubble", title: "还没有划线或想法", message: "阅读时选中文字即可记录")
            } else {
                List {
                    ForEach(groupedNotes, id: \.bookKey) { group in
                        Section {
                            ForEach(group.notes) { note in
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(note.text.condensedWhitespace)
                                        .font(.system(size: 14))
                                        .lineLimit(3)
                                        .padding(.leading, 8)
                                        .overlay(alignment: .leading) {
                                            Rectangle()
                                                .fill(Color(hex: note.hexColor ?? HighlightColor.yellow.hex))
                                                .frame(width: 2.5)
                                        }
                                    if !note.notes.isEmpty {
                                        Text(note.notes)
                                            .font(.system(size: 12))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                            .padding(.leading, 8)
                                    }
                                    HStack(spacing: 6) {
                                        Text(note.chapter)
                                            .font(.system(size: 10))
                                            .foregroundStyle(.tertiary)
                                        Spacer()
                                        if let time = RelativeTime.text(fromJSONDate: note.date) {
                                            Text(time)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(.leading, 8)
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                                .onTapGesture { open(bookKey: group.bookKey) }
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    let note = group.notes[index]
                                    Task { await store.deleteNote(note) }
                                }
                            }
                        } header: {
                            HStack {
                                Text(store.books.first { $0.key == group.bookKey }?.name ?? group.name)
                                    .font(.system(size: 12, weight: .semibold))
                                Text("\(group.notes.count)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private var bookmarksList: some View {
        Group {
            if store.bookmarks.isEmpty {
                EmptyStateView(systemName: "bookmark", title: "还没有书签")
            } else {
                List {
                    ForEach(store.bookmarks) { bookmark in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bookmark.label.isEmpty ? "书签" : bookmark.label)
                                .font(.system(size: 14, weight: .medium))
                            HStack {
                                Text(bookmark.chapter)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "%.1f%%", (Double(bookmark.percentage) ?? 0) * 100))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { open(bookKey: bookmark.bookKey) }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            let bookmark = store.bookmarks[index]
                            Task { await store.deleteBookmark(bookmark) }
                        }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private var statsView: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    statCard(title: "划线", value: "\(store.notes.count)", unit: "条", icon: "highlighter")
                    statCard(title: "书签", value: "\(store.bookmarks.count)", unit: "个", icon: "bookmark.fill")
                }
                HStack(spacing: 12) {
                    statCard(title: "在读", value: "\(inProgressCount)", unit: "本", icon: "book")
                    statCard(title: "读完", value: "\(finishedCount)", unit: "本", icon: "checkmark.seal.fill")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("在读书籍")
                        .font(.system(size: 14, weight: .semibold))
                    ForEach(inProgressBooks) { book in
                        HStack(spacing: 12) {
                            BookCoverView(book: book, localImage: store.localCover(for: book))
                            .frame(width: 34)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(book.name)
                                    .font(.system(size: 13))
                                    .lineLimit(1)
                                ThinProgressBar(progress: store.progress(for: book.key))
                            }
                            Text("\(Int(store.progress(for: book.key) * 100))%")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
            }
            .padding(16)
        }
    }

    private func statCard(title: String, value: String, unit: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(Color.brand)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 22, weight: .semibold))
                    .monospacedDigit()
                Text(unit)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private var inProgressBooks: [LibraryBook] {
        store.books.filter { store.progress(for: $0.key) > 0.001 && store.progress(for: $0.key) < 0.999 }
            .sorted { store.progress(for: $0.key) > store.progress(for: $1.key) }
    }

    private var inProgressCount: Int { inProgressBooks.count }
    private var finishedCount: Int { store.books.filter { store.progress(for: $0.key) >= 0.999 }.count }

    private struct NoteGroup {
        let bookKey: String
        let name: String
        let notes: [NoteRecord]
    }

    private var groupedNotes: [NoteGroup] {
        Dictionary(grouping: store.notes, by: \.bookKey)
            .map { key, value in
                NoteGroup(
                    bookKey: key,
                    name: store.books.first { $0.key == key }?.name ?? "未知书籍",
                    notes: value.sorted { ($0.updatedAt ?? 0) > ($1.updatedAt ?? 0) }
                )
            }
            .sorted { ($0.notes.first?.updatedAt ?? 0) > ($1.notes.first?.updatedAt ?? 0) }
    }

    private func open(bookKey: String) {
        if let book = store.books.first(where: { $0.key == bookKey }) {
            selectedBook = book
        }
    }
}

// MARK: - Profile

struct ProfileView: View {
    @EnvironmentObject private var store: AppStore
    @State private var showLogoutConfirm = false
    @State private var showServerInfo = false

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(Color.brandSoft)
                                .frame(width: 52, height: 52)
                            Text(initials)
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Color.brand)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(store.user?.username ?? store.config.username)
                                .font(.system(size: 16, weight: .semibold))
                            Text(store.user?.isAdmin == true ? "管理员" : "读者")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }

                Section("阅读数据") {
                    LabeledRow("划线想法", value: "\(store.notes.count)")
                    LabeledRow("书签", value: "\(store.bookmarks.count)")
                    LabeledRow("书籍总数", value: "\(store.books.count)")
                    LabeledRow("本地占用", value: BookStore.sizeOfDownloadedBooks().fileSizeText)
                }

                Section("服务器") {
                    Button {
                        showServerInfo = true
                    } label: {
                        HStack {
                            Text("服务地址")
                            Spacer()
                            Text(store.config.baseURL)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .buttonStyle(.plain)
                }

                Section("关于") {
                    LabeledRow("版本", value: appVersion)
                    LabeledRow("阅读引擎", value: "Readium 3.11")
                    Link(destination: URL(string: "https://github.com/readium/swift-toolkit")!) {
                        HStack {
                            Text("开源许可")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Section {
                    Button("退出登录", role: .destructive) {
                        showLogoutConfirm = true
                    }
                }
            }
            .navigationTitle("我的")
            .confirmationDialog("确定退出登录？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) { store.logout() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("本地已下载的书籍不会被删除")
            }
            .alert("服务器", isPresented: $showServerInfo) {
                Button("好", role: .cancel) {}
            } message: {
                Text(store.config.baseURL)
            }
        }
    }

    private var initials: String {
        let name = store.user?.username ?? store.config.username
        return String(name.prefix(1)).uppercased()
    }

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}
