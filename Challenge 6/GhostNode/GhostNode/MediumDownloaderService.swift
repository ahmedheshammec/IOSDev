import Foundation

// MARK: - Errors

enum MediumFetchError: LocalizedError {
    case invalidURL
    case networkError(Error)
    case httpError(Int)
    case decodingError

    var errorDescription: String? {
        switch self {
        case .invalidURL:           return "Not a valid Medium URL."
        case .networkError(let e): return e.localizedDescription
        case .httpError(let c):    return "Server returned HTTP \(c)."
        case .decodingError:       return "Could not decode the article."
        }
    }
}

// MARK: - Service

enum MediumDownloaderService {

    // MARK: Paths

    static var archiveRoot: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MediumArchive", isDirectory: true)
    }

    static func articleFolder(slug: String) -> URL {
        archiveRoot.appendingPathComponent(slug, isDirectory: true)
    }

    // MARK: URL Building

    /// Prepend the freedium mirror to any Medium URL.
    static func freediumURL(for input: String) -> URL? {
        var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed.hasPrefix("https://freedium-mirror.cfd/") {
            return URL(string: trimmed)
        }

        if !trimmed.lowercased().hasPrefix("http") {
            trimmed = "https://" + trimmed
        }

        return URL(string: "https://freedium-mirror.cfd/" + trimmed)
    }

    // MARK: Fetch

    static func fetchHTML(from url: URL) async throws -> String {
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue(
            "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8",
            forHTTPHeaderField: "Accept"
        )
        req.setValue("en-US,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        req.setValue("https://freedium-mirror.cfd/", forHTTPHeaderField: "Referer")
        req.setValue(
            "Mozilla/5.0 (Linux; Android 6.0; Nexus 5 Build/MRA58N) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Mobile Safari/537.36",
            forHTTPHeaderField: "User-Agent"
        )
        req.setValue("1", forHTTPHeaderField: "Upgrade-Insecure-Requests")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw MediumFetchError.networkError(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw MediumFetchError.networkError(URLError(.badServerResponse))
        }
        guard 200..<300 ~= http.statusCode else {
            throw MediumFetchError.httpError(http.statusCode)
        }
        guard let html = String(data: data, encoding: .utf8)
                      ?? String(data: data, encoding: .isoLatin1) else {
            throw MediumFetchError.decodingError
        }
        return html
    }

    // MARK: Metadata Extraction

    static func extractMetadata(
        from html: String,
        originalURL: String
    ) -> (title: String, author: String, wordCount: Int, readingTime: Int) {
        let title     = extractTitle(from: html)
        let author    = extractAuthor(from: html)
        let wordCount = estimateWordCount(from: html)
        let readTime  = max(1, wordCount / 200)
        return (title, author, wordCount, readTime)
    }

    static func makeSlug(from title: String) -> String {
        let base = title
            .lowercased()
            .replacingOccurrences(of: "[^a-z0-9\\s]", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "\\s+", with: "-", options: .regularExpression)
        let slug = String(base.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return slug.isEmpty ? UUID().uuidString : slug
    }

    private static func extractTitle(from html: String) -> String {
        // Try <title> tag
        if let s = html.range(of: "<title", options: .caseInsensitive),
           let gt = html.range(of: ">", range: s.upperBound..<html.endIndex),
           let end = html.range(of: "</title>", options: .caseInsensitive, range: gt.upperBound..<html.endIndex) {
            let raw = String(html[gt.upperBound..<end.lowerBound])
                .replacingOccurrences(of: " - Freedium", with: "")
                .trimmingCharacters(in: .whitespaces)
            if !raw.isEmpty && raw.lowercased() != "freedium" { return raw }
        }
        // Fallback: first <h1>
        if let s = html.range(of: "<h1", options: .caseInsensitive),
           let gt = html.range(of: ">", range: s.upperBound..<html.endIndex),
           let end = html.range(of: "</h1>", options: .caseInsensitive, range: gt.upperBound..<html.endIndex) {
            let raw = String(html[gt.upperBound..<end.lowerBound])
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            if !raw.isEmpty { return raw }
        }
        return "Untitled Article"
    }

    private static func extractAuthor(from html: String) -> String {
        let patterns = ["og:article:author", "property=\"author\"", "name=\"author\""]
        for pattern in patterns {
            guard let r = html.range(of: pattern, options: .caseInsensitive) else { continue }
            let searchEnd = html.index(r.upperBound, offsetBy: 300, limitedBy: html.endIndex) ?? html.endIndex
            if let cr = html.range(of: "content=\"", options: .caseInsensitive, range: r.upperBound..<searchEnd),
               let er = html.range(of: "\"", range: cr.upperBound..<html.endIndex) {
                let author = String(html[cr.upperBound..<er.lowerBound]).trimmingCharacters(in: .whitespaces)
                if !author.isEmpty { return author }
            }
        }
        return "Unknown Author"
    }

    private static func estimateWordCount(from html: String) -> Int {
        let stripped = html
            .replacingOccurrences(of: "<script[^>]*>[\\s\\S]*?</script>", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "<style[^>]*>[\\s\\S]*?</style>",   with: " ", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>",       with: " ", options: .regularExpression)
            .replacingOccurrences(of: "&[^;]{1,8};",   with: " ", options: .regularExpression)
        let words = stripped.split { $0.isWhitespace || $0.isNewline }
        return max(0, words.count - 100)
    }

    // MARK: Save to Archive

    static func saveArticle(html: String, article: MediumArticle) async throws {
        let folder = articleFolder(slug: article.slug)
        let assets = folder.appendingPathComponent("assets", isDirectory: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

        // Download images and rewrite paths to local
        let finalHTML = await downloadAndRewriteImages(in: html, assetsFolder: assets)

        // Write index.html
        try finalHTML.write(to: folder.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)

        // Write metadata.json
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        let metaData = try encoder.encode(article)
        try metaData.write(to: folder.appendingPathComponent("metadata.json"))
    }

    private static func downloadAndRewriteImages(in html: String, assetsFolder: URL) async -> String {
        // Match absolute image URLs in src attributes
        let pattern = #"src=["'](https?://[^"'\s]+\.(?:jpg|jpeg|png|gif|webp|svg|avif)(?:\?[^"']*)?)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return html
        }

        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))

        var rewritten = html
        var cache: [String: String] = [:]

        for match in matches {
            guard let urlRange = Range(match.range(at: 1), in: html) else { continue }
            let srcURL = String(html[urlRange])
            if cache[srcURL] != nil { continue }

            guard let imgURL = URL(string: srcURL) else { continue }

            do {
                let (data, _) = try await URLSession.shared.data(from: imgURL)
                var ext = imgURL.pathExtension
                if ext.contains("?") { ext = String(ext.split(separator: "?").first ?? "jpg") }
                if ext.isEmpty { ext = "jpg" }
                let filename = UUID().uuidString + "." + ext
                try data.write(to: assetsFolder.appendingPathComponent(filename))
                cache[srcURL] = "assets/\(filename)"
            } catch {
                continue
            }
        }

        for (original, local) in cache {
            rewritten = rewritten.replacingOccurrences(of: original, with: local)
        }
        return rewritten
    }

    // MARK: Load Archive

    static func loadSavedArticles() -> [MediumArticle] {
        guard FileManager.default.fileExists(atPath: archiveRoot.path) else { return [] }
        guard let subdirs = try? FileManager.default.contentsOfDirectory(
            at: archiveRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: .skipsHiddenFiles
        ) else { return [] }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        return subdirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("metadata.json")),
                  let article = try? decoder.decode(MediumArticle.self, from: data)
            else { return nil }
            return article
        }.sorted { $0.savedAt > $1.savedAt }
    }

    // MARK: Delete

    static func deleteArticle(slug: String) throws {
        try FileManager.default.removeItem(at: articleFolder(slug: slug))
    }
}
