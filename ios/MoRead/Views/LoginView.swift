import SwiftUI

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject private var store: AppStore
    @State private var address = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focus: Field?

    enum Field { case address, username, password }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#EAF4EF"), Color(hex: "#F7F8F7")],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 26) {
                    VStack(spacing: 10) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.brand)
                                .frame(width: 72, height: 72)
                            Image(systemName: "book.closed.fill")
                                .font(.system(size: 30, weight: .medium))
                                .foregroundStyle(.white)
                        }
                        .shadow(color: Color.brand.opacity(0.3), radius: 14, x: 0, y: 8)

                        Text("墨读")
                            .font(.system(size: 26, weight: .bold, design: .serif))
                        Text("连接你的私人书库")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 70)

                    VStack(spacing: 14) {
                        field(icon: "server.rack", placeholder: "服务器地址，如 http://192.168.1.10:8080", text: $address, field: .address)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .autocorrectionDisabled()

                        field(icon: "person", placeholder: "用户名", text: $username, field: .username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()

                        secureField
                    }
                    .padding(.horizontal, 24)

                    if let error {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isWorking {
                                ProgressView().tint(.white)
                            }
                            Text(isWorking ? "连接中…" : "登录")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(!canSubmit || isWorking)
                    .opacity(canSubmit ? 1 : 0.5)
                    .padding(.horizontal, 24)

                    Text("请先在你的服务器上启动 Books 并开启 HTTP 服务（ENABLE_HTTP_SERVER=true）")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)

                    Spacer(minLength: 40)
                }
            }
        }
        .onAppear {
            if address.isEmpty, let last = UserDefaults.standard.string(forKey: "moread.lastServerAddress") {
                address = last
            }
        }
    }

    private var canSubmit: Bool {
        !address.trimmingCharacters(in: .whitespaces).isEmpty && !username.isEmpty && !password.isEmpty
    }

    private var secureField: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            SecureField("密码", text: $password)
                .focused($focus, equals: .password)
                .submitLabel(.go)
                .onSubmit { Task { await submit() } }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
    }

    private func field(icon: String, placeholder: String, text: Binding<String>, field: Field) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            TextField(placeholder, text: text)
                .focused($focus, equals: field)
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(.systemBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.05), lineWidth: 1)
        )
    }

    private func submit() async {
        guard canSubmit else { return }
        focus = nil
        isWorking = true
        error = nil
        defer { isWorking = false }
        do {
            try await store.login(address: address, username: username, password: password)
            UserDefaults.standard.set(address, forKey: "moread.lastServerAddress")
            await store.reloadLibrary()
            await store.refreshRecords()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Book detail

struct BookDetailSheet: View {
    let book: LibraryBook
    let onRead: () -> Void

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var fullBook: LibraryBook?
    @State private var isDownloading = false
    @State private var downloaded = false
    @State private var showDeleteConfirm = false

    private var displayBook: LibraryBook { fullBook ?? book }

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 16) {
                        BookCoverView(book: displayBook, localImage: store.localCover(for: displayBook))
                            .frame(width: 104)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(displayBook.name)
                                .font(.system(size: 18, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            if !displayBook.author.isEmpty {
                                Text(displayBook.author)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 6) {
                                metaTag(displayBook.fileExtension.uppercased())
                                if displayBook.size > 0 {
                                    metaTag(displayBook.size.fileSizeText)
                                }
                                if !displayBook.charset.isEmpty {
                                    metaTag(displayBook.charset)
                                }
                            }
                            if store.progress(for: displayBook.key) > 0 {
                                VStack(alignment: .leading, spacing: 4) {
                                    ThinProgressBar(progress: store.progress(for: displayBook.key))
                                    Text("已读 \(Int(store.progress(for: displayBook.key) * 100))%")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.top, 4)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 20)

                    HStack(spacing: 12) {
                        Button {
                            startReading()
                        } label: {
                            Text(store.progress(for: displayBook.key) > 0 ? "继续阅读" : "开始阅读")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(isDownloading)

                        Button {
                            toggleDownload()
                        } label: {
                            Text(downloadButtonTitle)
                        }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(isDownloading || !displayBook.isRenderable)
                        .frame(width: 108)
                    }
                    .padding(.horizontal, 20)

                    if let progress = store.downloadProgress[displayBook.key] {
                        VStack(alignment: .leading, spacing: 6) {
                            ThinProgressBar(progress: progress, height: 4)
                            Text("下载中 \(Int(progress * 100))%")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 20)
                    }

                    infoSection

                    if !displayBook.description.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("简介")
                                .font(.system(size: 14, weight: .semibold))
                            Text(MarkdownStripper.plain(displayBook.description))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .lineSpacing(3)
                        }
                        .padding(.horizontal, 20)
                    }

                    if !displayBook.tagList.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("标签")
                                .font(.system(size: 14, weight: .semibold))
                            FlowTags(tags: displayBook.tagList)
                        }
                        .padding(.horizontal, 20)
                    }

                    if !displayBook.isRenderable {
                        Text("该格式（\(displayBook.fileExtension.uppercased())）暂不支持在 App 内直接阅读，请转换为 EPUB 或 TXT。")
                            .font(.system(size: 12))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 20)
                    }

                    Spacer(minLength: 30)
                }
                .padding(.top, 8)
            }
            .navigationTitle("书籍详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if downloaded {
                            Button("删除本地文件", role: .destructive) { showDeleteConfirm = true }
                        }
                        Button("刷新信息") { Task { await loadDetail() } }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .confirmationDialog("删除本地文件？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    store.removeDownload(displayBook)
                    downloaded = false
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("删除后需要重新下载才能离线阅读，阅读进度不会丢失。")
            }
            .task {
                downloaded = BookStore.isDownloaded(displayBook)
                await loadDetail()
                await store.cacheCover(for: displayBook)
            }
        }
    }

    private var downloadButtonTitle: String {
        if isDownloading { return "下载中" }
        return downloaded ? "已下载" : "下载"
    }

    private var infoSection: some View {
        VStack(spacing: 0) {
            if !displayBook.publisher.isEmpty {
                infoRow("出版社", displayBook.publisher)
            }
            if let published = displayBook.publishedAt, !published.isEmpty {
                infoRow("出版日期", published)
            }
            if let isbn = displayBook.isbn, !isbn.isEmpty {
                infoRow("ISBN", isbn)
            }
            if let series = displayBook.series, !series.isEmpty {
                infoRow("系列", series)
            }
            if let rating = displayBook.rating, !rating.isEmpty {
                infoRow("评分", rating)
            }
            if displayBook.page > 0 {
                infoRow("页数", "\(displayBook.page)")
            }
        }
        .padding(.horizontal, 20)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .frame(width: 70, alignment: .leading)
            Text(value)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary.opacity(0.85))
            Spacer()
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(.separator).opacity(0.35))
                .frame(height: 0.5)
        }
    }

    private func metaTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.brandSoft))
    }

    private func loadDetail() async {
        if let detail = try? await APIClient.shared.bookDetail(key: book.key) {
            fullBook = detail
        }
    }

    private func startReading() {
        let target = displayBook
        if BookStore.isDownloaded(target) {
            onRead()
            return
        }
        guard target.isRenderable else { return }
        isDownloading = true
        Task {
            await store.download(target)
            isDownloading = false
            downloaded = BookStore.isDownloaded(target)
            if downloaded {
                onRead()
            }
        }
    }

    private func toggleDownload() {
        let target = displayBook
        if downloaded {
            store.removeDownload(target)
            downloaded = false
            return
        }
        isDownloading = true
        Task {
            await store.download(target)
            isDownloading = false
            downloaded = BookStore.isDownloaded(target)
        }
    }
}

// MARK: - Tag flow

struct FlowTags: View {
    let tags: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows) { row in
                HStack(spacing: 8) {
                    ForEach(row.tags, id: \.self) { tag in
                        Text(tag)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color(.secondarySystemBackground)))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private struct TagRow: Identifiable {
        let id: Int
        let tags: [String]
    }

    /// Naive row packing — enough for a handful of short tags.
    private var rows: [TagRow] {
        var packed: [[String]] = []
        var current: [String] = []
        var width = 0
        for tag in tags {
            let estimate = tag.count * 13 + 24
            if width + estimate > 330, !current.isEmpty {
                packed.append(current)
                current = [tag]
                width = estimate
            } else {
                current.append(tag)
                width += estimate + 8
            }
        }
        if !current.isEmpty { packed.append(current) }
        return packed.enumerated().map { TagRow(id: $0.offset, tags: $0.element) }
    }
}
