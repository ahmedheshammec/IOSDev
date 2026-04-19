import SwiftUI

struct MediumArticleReaderView: View {
    let content: MediumWebView.Content
    let article: MediumArticle
    let isTemporary: Bool
    var onSaved: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var isSaving = false
    @State private var didSave = false
    @State private var saveError = ""
    @State private var showTagSheet = false
    @State private var tagInput = ""

    var body: some View {
        VStack(spacing: 0) {
            MediumWebView(content: content)

            Divider()

            // ── Reader Toolbar ──────────────────────────────────────
            HStack(spacing: 0) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)

                Spacer()

                VStack(alignment: .center, spacing: 2) {
                    Text(article.title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text("\(article.author) · \(article.readingTime) min read")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Save button — only shown for temporary (not-yet-saved) articles
                if isTemporary {
                    Button {
                        showTagSheet = true
                    } label: {
                        Group {
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                            } else if didSave {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                            }
                        }
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .disabled(isSaving || didSave)
                } else {
                    // Spacer to balance layout for saved articles
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(.systemBackground))
            .padding(.bottom, safeAreaBottom)
        }
        .ignoresSafeArea(edges: [.top, .bottom])
        .sheet(isPresented: $showTagSheet) {
            tagSheet
        }
        .alert("Save Failed", isPresented: Binding(
            get: { !saveError.isEmpty },
            set: { if !$0 { saveError = "" } }
        )) {
            Button("OK") { saveError = "" }
        } message: {
            Text(saveError)
        }
    }

    // MARK: - Tag Sheet

    @ViewBuilder
    private var tagSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("ai, swift, dev", text: $tagInput)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Tags (comma-separated, optional)")
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Offline-ready", systemImage: "wifi.slash")
                        Label("Images downloaded", systemImage: "photo.on.rectangle")
                        Label("Saved to your archive", systemImage: "archivebox")
                    }
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } header: {
                    Text("What happens when you save")
                }
            }
            .navigationTitle("Save Article")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { showTagSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        showTagSheet = false
                        performSave()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }

    // MARK: - Save Logic

    private func performSave() {
        guard case .htmlString(let html) = content else { return }

        let parsedTags = tagInput
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        var articleToSave = article
        articleToSave.tags = parsedTags
        articleToSave.savedAt = Date()

        isSaving = true

        Task {
            do {
                try await MediumDownloaderService.saveArticle(html: html, article: articleToSave)
                await MainActor.run {
                    isSaving = false
                    didSave = true
                    onSaved?()
                }
            } catch {
                await MainActor.run {
                    isSaving = false
                    saveError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Helpers

    private var safeAreaBottom: CGFloat {
        (UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first?.safeAreaInsets.bottom) ?? 0
    }
}
