import SwiftUI
import Photos
import UIKit

struct InstagramDownloaderView: View {
    private enum DownloadKind {
        case reel(url: String)
        case photo(urls: [String])
        case mixed(videoURLs: [String], imageURLs: [String])
    }

    @State private var linkInput = ""
    @State private var statusMessage = "Paste an Instagram post/reel link, then tap Download."
    @State private var isDownloading = false
    @State private var downloadProgress: Double?
    @State private var showAlert = false
    @State private var alertMessage = ""

    var body: some View {
        VStack(spacing: 14) {
            Image("instagram")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)

            Text("Instagram")
                .font(.title2.bold())

            Text("Reel / Photo Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste Instagram reel or post link", text: $linkInput)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6))
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                Button(action: pasteFromClipboard) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.body)
                        .padding(10)
                        .background(Color(.systemGray6))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .accessibilityLabel("Paste from clipboard")
            }

            Button(action: startDownload) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(isDownloading ? "Downloading..." : "Download")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: 140)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isDownloading || linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if isDownloading {
                DownloadProgressIndicator(progress: downloadProgress)
            }

            Text(statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .offset(y: -70)
        .padding()
        .navigationTitle("Instagram")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Error", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            presentError("Clipboard is empty.")
            return
        }

        linkInput = text
        statusMessage = "Link pasted from clipboard."
    }

    private func startDownload() {
        guard !isDownloading else { return }
        Task {
            await runDownload()
        }
    }

    @MainActor
    private func runDownload() async {
        let input = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            presentError("Please enter an Instagram URL.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "Instagram", platform: "Instagram")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Resolving link..."
            let resolvedURL = await resolveShareURL(input)

            statusMessage = "Fetching media info..."
            let html = try await fetchHTML(urlString: resolvedURL)
            let media = try extractMedia(from: html, resolvedURL: resolvedURL)

            switch media {
            case .reel(let mediaURL):
                statusMessage = "Detected reel. Downloading video..."
                let localVideoURL = try await downloadMedia(
                    from: mediaURL,
                    filePrefix: "video_\(seedTimestamp())",
                    defaultExtension: "mp4",
                    onProgress: { progress in
                        downloadProgress = progress
                        let msg = "Downloading reel… \(Int(progress * 100))%"
                        statusMessage = msg
                        if #available(iOS 16.2, *) {
                            LiveActivityManager.shared.update(progress: progress, status: msg)
                        }
                    }
                )

                statusMessage = "Saving reel to gallery..."
                if #available(iOS 16.2, *) {
                    LiveActivityManager.shared.update(progress: 0.97, status: "Saving…", phase: .saving)
                }
                try await saveToPhotoLibrary(videoFileURL: localVideoURL)
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. Reel saved to Photos."

            case .photo(let mediaURLs):
                statusMessage = "Detected photo post. Downloading image..."
                let localImageURLs = try await downloadImages(mediaURLs)
                guard !localImageURLs.isEmpty else {
                    throw InstagramDownloaderError.downloadFailed
                }

                statusMessage = "Saving photo to gallery..."
                try await saveToPhotoLibrary(imageFileURLs: localImageURLs)
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. \(localImageURLs.count) photo(s) saved to Photos."

            case .mixed(let videoURLs, let imageURLs):
                let total = videoURLs.count + imageURLs.count
                statusMessage = "Detected carousel (\(total) items). Downloading..."

                var savedVideos = 0
                for (i, videoURL) in videoURLs.enumerated() {
                    let prefix = "video_\(seedTimestamp())_\(i)"
                    if let localURL = try? await downloadMediaIfAvailable(
                        from: videoURL, filePrefix: prefix, defaultExtension: "mp4",
                        onProgress: { p in
                            let base = Double(i) / Double(total)
                            let combined = base + p / Double(total)
                            downloadProgress = combined
                            let msg = "Downloading video \(i + 1)/\(videoURLs.count)… \(Int(p * 100))%"
                            statusMessage = msg
                            if #available(iOS 16.2, *) {
                                LiveActivityManager.shared.update(progress: combined, status: msg)
                            }
                        }
                    ) {
                        try await saveToPhotoLibrary(videoFileURL: localURL)
                        savedVideos += 1
                    }
                }

                statusMessage = "Downloading photos..."
                let localImageURLs = try await downloadImages(imageURLs)
                if !localImageURLs.isEmpty {
                    try await saveToPhotoLibrary(imageFileURLs: localImageURLs)
                }

                let savedPhotos = localImageURLs.count
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. \(savedVideos) video(s) and \(savedPhotos) photo(s) saved to Photos."
            }
        } catch {
            let message = error.localizedDescription
            statusMessage = "Failed: \(message)"
            if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: false) }
            presentError(message)
        }
    }

    private func resolveShareURL(_ value: String) async -> String {
        guard value.lowercased().hasPrefix("http"), let url = URL(string: value) else {
            return value
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return response.url?.absoluteString ?? value
        } catch {
            return value
        }
    }

    private func fetchHTML(urlString: String) async throws -> String {
        // Fetch both the main page and the embed page and combine them.
        // The main page carries og:video / JSON data; the embed page exposes
        // a <video src="…"> tag directly — either alone may be missing the mp4 URL.
        let main = (try? await fetchHTMLFromURL(normalizeInstagramURL(urlString))) ?? ""
        var embed = ""
        if let embedURLStr = embedURL(from: urlString) {
            embed = (try? await fetchHTMLFromURL(embedURLStr)) ?? ""
        }
        let combined = main + embed
        guard !combined.isEmpty else {
            throw InstagramDownloaderError.requestFailed
        }
        // Debug: log how many characters were fetched from each source
        print("[ByteRaptor] main page: \(main.count) chars, embed page: \(embed.count) chars")
        return combined
    }

    private func fetchHTMLFromURL(_ urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw InstagramDownloaderError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw InstagramDownloaderError.requestFailed
        }

        return html
    }

    private func embedURL(from urlString: String) -> String? {
        guard var components = URLComponents(string: urlString) else { return nil }
        var path = components.path
        if path.hasSuffix("/") { path = String(path.dropLast()) }
        components.path = path + "/embed/captioned/"
        components.query = nil
        components.fragment = nil
        return components.url?.absoluteString
    }

    private func normalizeInstagramURL(_ rawURL: String) -> String {
        guard var components = URLComponents(string: rawURL) else { return rawURL }
        components.query = nil
        components.fragment = nil
        let path = components.path
        if !path.hasSuffix("/") {
            components.path = path + "/"
        }
        return components.url?.absoluteString ?? rawURL
    }

    private func extractMedia(from html: String, resolvedURL: String) throws -> DownloadKind {
        // Trusted patterns: the HTML context guarantees these are video, so only a CDN
        // domain check is needed — Instagram video CDN URLs often lack a .mp4 extension.
        //
        // Instagram's embed page stores JSON double-escaped inside a JS string, so JSON
        // quote delimiters appear as \" (backslash + quote) in the HTML.  The inner pattern
        // ((?:[^"\\]|\\.)+) matches the escaped value including \\\ slash sequences.
        let trustedVideoPatterns = [
            ##"\\"video_url\\":\\"((?:[^"\\]|\\[^"])+)\\""##,    // embed page double-escaped JSON
            ##"\\"playback_url\\":\\"((?:[^"\\]|\\[^"])+)\\""##, // embed page double-escaped JSON
            #"\"video_url\"\s*:\s*\"([^\"]+)\""#,              // regular JSON
            #"\"playback_url\"\s*:\s*\"([^\"]+)\""#,           // regular JSON
            #"<video[^>]+\ssrc=\"([^\"]+)\""#,                 // <video> tag double-quoted
            #"<video[^>]+\ssrc='([^']+)'"#,                    // <video> tag single-quoted
        ]

        // Strict patterns: these match generic fields that could also hold image URLs,
        // so we require .mp4 in the URL to avoid false positives.
        let strictVideoPatterns = [
            #"property=\"og:video\" content=\"([^\"]+\.mp4[^\"]*)\""#,
            #"property=\"og:video:secure_url\" content=\"([^\"]+\.mp4[^\"]*)\""#,
            #"\"contentUrl\"\s*:\s*\"([^\"]+\.mp4[^\"]*)\""#,
            #"\"baseUrl\"\s*:\s*\"([^\"]+\.mp4[^\"]*)\""#,
            #"\"url\"\s*:\s*\"([^\"]+\.mp4[^\"]*)\""#,
            #"\"src\"\s*:\s*\"([^\"]+\.mp4[^\"]*)\""#,
        ]

        let imagePatterns = [
            #"property=\"og:image\" content=\"([^\"]+)\""#,
            ##"\\"display_url\\":\\"((?:[^"\\]|\\[^"])+)\\""##,  // embed double-escaped JSON
            #"\"display_url\"\s*:\s*\"([^\"]+)\""#,               // regular JSON
            #"\"thumbnail_src\"\s*:\s*\"([^\"]+)\""#,
            #"\"image_versions2\"[\s\S]*?\"url\"\s*:\s*\"([^\"]+)\""#
        ]

        let videoURLs = deduplicate(
            trustedVideoPatterns.flatMap { allMatches(in: html, pattern: $0) }
                .map(decodeEscapedURL)
                .filter { isLikelyInstagramCDNURL($0) }
            +
            strictVideoPatterns.flatMap { allMatches(in: html, pattern: $0) }
                .map(decodeEscapedURL)
                .filter { isLikelyInstagramVideoURL($0) }
        )

        let imageURLs = deduplicate(
            imagePatterns.flatMap { allMatches(in: html, pattern: $0) }
                .map(decodeEscapedURL)
                .filter { isLikelyInstagramImageURL($0) }
        )

        print("[ByteRaptor] videoURLs found: \(videoURLs.count), imageURLs found: \(imageURLs.count)")

        let lowerResolved = resolvedURL.lowercased()
        let isReelURL = lowerResolved.contains("/reel/") || lowerResolved.contains("/tv/")

        if isReelURL {
            if let first = videoURLs.first { return .reel(url: first) }
            if !imageURLs.isEmpty { return .photo(urls: imageURLs) }
        }

        if !videoURLs.isEmpty && !imageURLs.isEmpty {
            return .mixed(videoURLs: videoURLs, imageURLs: imageURLs)
        }
        if !videoURLs.isEmpty {
            return .reel(url: videoURLs.first!)
        }
        if !imageURLs.isEmpty {
            return .photo(urls: imageURLs)
        }

        throw InstagramDownloaderError.noMediaFound
    }

    private func isLikelyInstagramCDNURL(_ value: String) -> Bool {
        guard value.hasPrefix("http") else { return false }
        guard let host = URL(string: value)?.host?.lowercased() else { return false }
        return host.contains("cdninstagram") || host.contains("fbcdn") || host.contains("scontent")
    }

    private func isLikelyInstagramVideoURL(_ value: String) -> Bool {
        guard value.hasPrefix("http") else { return false }
        // Require .mp4 for ambiguous patterns — CDN domains serve both images and videos.
        return value.lowercased().contains(".mp4")
    }

    private func isLikelyInstagramImageURL(_ value: String) -> Bool {
        return isLikelyInstagramCDNURL(value)
    }

    private func downloadImages(_ urls: [String]) async throws -> [URL] {
        var output: [URL] = []
        var seen = Set<String>()
        let timestamp = seedTimestamp()
        let total = Double(max(urls.count, 1))

        for (index, url) in urls.enumerated() where !seen.contains(url) {
            seen.insert(url)
            if let localURL = try await downloadMediaIfAvailable(
                from: url,
                filePrefix: index == 0 ? "photo_\(timestamp)" : "photo_\(timestamp)_\(index)",
                defaultExtension: "jpg",
                onProgress: { progress in
                    let overall = (Double(index) + progress) / total
                    downloadProgress = overall
                    statusMessage = "Detected photo post. Downloading image... \(Int(overall * 100))%"
                }
            ) {
                output.append(localURL)
            }
        }

        return output
    }

    private func downloadMedia(
        from remoteURL: String,
        filePrefix: String,
        defaultExtension: String,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> URL {
        guard let localURL = try await downloadMediaIfAvailable(
            from: remoteURL,
            filePrefix: filePrefix,
            defaultExtension: defaultExtension,
            onProgress: onProgress
        ) else {
            throw InstagramDownloaderError.downloadFailed
        }
        return localURL
    }

    private func downloadMediaIfAvailable(
        from remoteURL: String,
        filePrefix: String,
        defaultExtension: String,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> URL? {
        guard let url = URL(string: remoteURL) else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.instagram.com/", forHTTPHeaderField: "Referer")

        do {
            onProgress?(0)
            let (tempURL, response) = try await performProgressDownload(request: request, onProgress: onProgress)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                return nil
            }

            let fileExtension = inferFileExtension(from: url, response: response, defaultExtension: defaultExtension)
            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(filePrefix).\(fileExtension)")

            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.moveItem(at: tempURL, to: outputURL)

            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            guard let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 0 else {
                try? FileManager.default.removeItem(at: outputURL)
                return nil
            }

            return outputURL
        } catch {
            return nil
        }
    }

    private func saveToPhotoLibrary(videoFileURL: URL) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw InstagramDownloaderError.photoAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: videoFileURL)
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: InstagramDownloaderError.saveFailed)
                }
            }
        }
    }

    private func saveToPhotoLibrary(imageFileURLs: [URL]) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw InstagramDownloaderError.photoAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                for fileURL in imageFileURLs {
                    if let image = UIImage(contentsOfFile: fileURL.path),
                       let jpegData = image.jpegData(compressionQuality: 1.0) {
                        let request = PHAssetCreationRequest.forAsset()
                        let options = PHAssetResourceCreationOptions()
                        options.uniformTypeIdentifier = "public.jpeg"
                        request.addResource(with: .photo, data: jpegData, options: options)
                    }
                }
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: InstagramDownloaderError.saveFailed)
                }
            }
        }
    }

    private func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: range)

        var output: [String] = []
        for match in matches {
            guard match.numberOfRanges > 1,
                  let outputRange = Range(match.range(at: 1), in: text) else {
                continue
            }
            output.append(String(text[outputRange]))
        }
        return output
    }

    private func decodeEscapedURL(_ rawValue: String) -> String {
        var value = rawValue
            // Instagram's embed page double-encodes JSON: each URL slash becomes \\\ + /
            // (three backslashes + slash). Decode this BEFORE the single \/ replacement.
            .replacingOccurrences(of: "\\\\\\/", with: "/")  // \\\ + / -> /
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")

        if value.contains("\\x26") {
            value = value.replacingOccurrences(of: "\\x26", with: "&")
        }

        if (value.hasPrefix("http%3A") || value.hasPrefix("https%3A")),
           let decoded = value.removingPercentEncoding,
           decoded.hasPrefix("http") {
            return decoded
        }

        return value
    }

    private func deduplicate(_ values: [String]) -> [String] {
        // Deduplicate by URL path only — the same CDN asset fetched from main page vs embed
        // page gets different signed query parameters, so full-string comparison misses dups.
        var seenPaths = Set<String>()
        var output: [String] = []
        for value in values {
            let key = URL(string: value)?.path ?? value
            if !seenPaths.contains(key) {
                seenPaths.insert(key)
                output.append(value)
            }
        }
        return output
    }

    private func inferFileExtension(from remoteURL: URL, response: URLResponse?, defaultExtension: String) -> String {
        let preferredFromURL = remoteURL.pathExtension.lowercased()
        if !preferredFromURL.isEmpty {
            return preferredFromURL
        }

        if let suggested = response?.suggestedFilename {
            let ext = URL(fileURLWithPath: suggested).pathExtension.lowercased()
            if !ext.isEmpty {
                return ext
            }
        }

        if let mime = response?.mimeType?.lowercased() {
            if mime.contains("mp4") { return "mp4" }
            if mime.contains("quicktime") { return "mov" }
            if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
            if mime.contains("png") { return "png" }
            if mime.contains("webp") { return "webp" }
        }

        return defaultExtension
    }

    private func seedTimestamp() -> String {
        String(Int(Date().timeIntervalSince1970))
    }

    private var userAgent: String {
        "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    }

    private func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

private enum InstagramDownloaderError: LocalizedError {
    case invalidURL
    case requestFailed
    case noMediaFound
    case downloadFailed
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid Instagram URL."
        case .requestFailed:
            return "Could not load the Instagram page."
        case .noMediaFound:
            return "Could not detect reel/photo media from this link."
        case .downloadFailed:
            return "Download failed. Try again with another public link."
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The download completed but saving to Photos failed."
        }
    }
}

#Preview {
    InstagramDownloaderView()
}
