import SwiftUI

struct MediumNodeView: View {

    // MARK: - State

    @State private var urlInput = ""
    @State private var isFetching = false
    @State private var fetchError = ""

    @State private var savedArticles: [MediumArticle] = []
    @State private var searchText = ""
    @State private var activeTag = ""

    @State private var readerItem: ReaderItem? = nil

    // MARK: - Reader Item

    struct ReaderItem: Identifiable {
        let id = UUID()
        let content: MediumWebView.Content
        let article: MediumArticle
        let isTemporary: Bool
    }

    // MARK: - Derived

    private var filteredArticles: [MediumArticle] {
        var list = savedArticles
        if !searchText.isEmpty {
            list = list.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.author.localizedCaseInsensitiveContains(searchText) ||
                $0.tags.contains { $0.localizedCaseInsensitiveContains(searchText) }
            }
        }
        if !activeTag.isEmpty {
            list = list.filter { $0.tags.contains(activeTag) }
        }
        return list
    }

    private var allTags: [String] {
        Array(Set(savedArticles.flatMap { $0.tags })).sorted()
    }

    // MARK: - Body

    var body: some View {
        List {
            // ── URL Input ──────────────────────────────────────────
            Section("Read Article") {
                HStack(spacing: 8) {
                    TextField("Paste Medium URL", text: $urlInput)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.go)
                        .onSubmit { fetchAndRead() }

                    // Paste from clipboard
                    Button {
                        if let clip = UIPasteboard.general.string, !clip.isEmpty {
                            urlInput = clip
                        }
                    } label: {
                        Image(systemName: "doc.on.clipboard")
                            .foregroundStyle(.blue)
                    }
                    .buttonStyle(.plain)

                    if isFetching {
                        ProgressView()
                    } else {
                        Button("Read") { fetchAndRead() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(urlInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                if !fetchError.isEmpty {
                    Text(fetchError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            // ── Archive ────────────────────────────────────────────
            Section {
                if savedArticles.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "archivebox")
                            .font(.largeTitle)
                            .foregroundStyle(.tertiary)
                        Text("No saved articles yet")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text("Paste a Medium URL above, read it, then tap ↓ to save it offline.")
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                } else {
                    // Tag filter chips
                    if !allTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                TagFilterChip(label: "All", isSelected: activeTag.isEmpty) {
                                    activeTag = ""
                                }
                                ForEach(allTags, id: \.self) { tag in
                                    TagFilterChip(label: tag, isSelected: activeTag == tag) {
                                        activeTag = activeTag == tag ? "" : tag
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                    }

                    // Article rows
                    ForEach(filteredArticles) { article in
                        Button {
                            openSaved(article)
                        } label: {
                            ArticleRow(article: article)
                        }
                        .buttonStyle(.plain)
                    }
                    .onDelete(perform: deleteArticles)
                }
            } header: {
                Text(savedArticles.isEmpty
                     ? "Offline Archive"
                     : "Offline Archive · \(savedArticles.count) article\(savedArticles.count == 1 ? "" : "s")")
            }
        }
        .navigationTitle("Medium Node")
        .searchable(text: $searchText, prompt: "Search title, author, tag")
        .onAppear(perform: loadArchive)
        .fullScreenCover(item: $readerItem) { item in
            MediumArticleReaderView(
                content: item.content,
                article: item.article,
                isTemporary: item.isTemporary,
                onSaved: loadArchive
            )
        }
    }

    // MARK: - Actions

    private func fetchAndRead() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }

        guard let url = MediumDownloaderService.freediumURL(for: trimmed) else {
            fetchError = "Could not build a Freedium URL from the input."
            return
        }

        isFetching = true
        fetchError = ""

        Task {
            do {
                let html = try await MediumDownloaderService.fetchHTML(from: url)
                let (title, author, wordCount, readingTime) = MediumDownloaderService.extractMetadata(
                    from: html, originalURL: trimmed
                )
                let slug = MediumDownloaderService.makeSlug(from: title)
                let article = MediumArticle(
                    slug: slug,
                    title: title,
                    author: author,
                    originalURL: trimmed,
                    savedAt: .distantPast,   // updated at actual save time
                    readingTime: readingTime,
                    tags: [],
                    coverImage: nil,
                    wordCount: wordCount
                )
                await MainActor.run {
                    isFetching = false
                    readerItem = ReaderItem(
                        content: .htmlString(html),
                        article: article,
                        isTemporary: true
                    )
                }
            } catch {
                await MainActor.run {
                    isFetching = false
                    fetchError = error.localizedDescription
                }
            }
        }
    }

    private func openSaved(_ article: MediumArticle) {
        let folder = MediumDownloaderService.articleFolder(slug: article.slug)
        readerItem = ReaderItem(
            content: .localFile(folder: folder),
            article: article,
            isTemporary: false
        )
    }

    private func loadArchive() {
        savedArticles = MediumDownloaderService.loadSavedArticles()
    }

    private func deleteArticles(at offsets: IndexSet) {
        let toDelete = offsets.map { filteredArticles[$0] }
        for article in toDelete {
            try? MediumDownloaderService.deleteArticle(slug: article.slug)
        }
        loadArchive()
    }
}

// MARK: - Article Row

private struct ArticleRow: View {
    let article: MediumArticle

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(article.title)
                .font(.headline)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text("\(article.author) · \(article.readingTime) min · \(article.wordCount) words")
                .font(.caption)
                .foregroundStyle(.secondary)

            if !article.tags.isEmpty {
                HStack(spacing: 4) {
                    ForEach(article.tags.prefix(4), id: \.self) { tag in
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color(.systemGray5))
                            .clipShape(Capsule())
                    }
                }
            }

            Text(article.savedAt, style: .date)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Tag Filter Chip

private struct TagFilterChip: View {
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(isSelected ? Color.accentColor : Color(.systemGray5))
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        MediumNodeView()
    }
}
