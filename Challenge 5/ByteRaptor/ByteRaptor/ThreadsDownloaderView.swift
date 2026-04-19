import SwiftUI
import Photos
import UIKit

struct ThreadsDownloaderView: View {
    @Environment(\.colorScheme) private var colorScheme

    private enum DownloadKind {
        case video(url: String)
        case photo(urls: [String])
    }

    @State private var linkInput = ""
    @State private var statusMessage = "Paste a Threads post link, then tap Download."
    @State private var isDownloading = false
    @State private var downloadProgress: Double?
    @State private var showAlert = false
    @State private var alertMessage = ""

    var body: some View {
        VStack(spacing: 14) {
            Image("threads")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                .frame(width: 56, height: 56)

            Text("Threads")
                .font(.title2.bold())

            Text("Video / Photo Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste Threads post link", text: $linkInput)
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
        .navigationTitle("Threads")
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
            presentError("Please enter a Threads URL.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "Threads", platform: "Threads")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Resolving link..."
            let resolvedURL = await resolveShareURL(input)

            statusMessage = "Fetching media info..."
            let html = try await fetchEmbedHTML(urlString: resolvedURL)
            let media = try extractMedia(from: html)

            switch media {
            case .video(let videoURL):
                statusMessage = "Detected video. Downloading..."
                let localVideoURL = try await downloadMedia(
                    from: videoURL,
                    filePrefix: "video_\(seedTimestamp())",
                    defaultExtension: "mp4",
                    onProgress: { progress in
                        downloadProgress = progress
                        let msg = "Downloading video… \(Int(progress * 100))%"
                        statusMessage = msg
                        if #available(iOS 16.2, *) {
                            LiveActivityManager.shared.update(progress: progress, status: msg)
                        }
                    }
                )

                statusMessage = "Saving video to gallery..."
                if #available(iOS 16.2, *) {
                    LiveActivityManager.shared.update(progress: 0.97, status: "Saving…", phase: .saving)
                }
                try await saveToPhotoLibrary(videoFileURL: localVideoURL)
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. Video saved to Photos."

            case .photo(let imageURLs):
                statusMessage = "Detected photo post. Downloading image..."
                let localImageURLs = try await downloadImages(imageURLs)
                guard !localImageURLs.isEmpty else {
                    throw ThreadsDownloaderError.downloadFailed
                }

                statusMessage = "Saving photo to gallery..."
                try await saveToPhotoLibrary(imageFileURLs: localImageURLs)
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. \(localImageURLs.count) photo(s) saved to Photos."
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

    private func fetchEmbedHTML(urlString: String) async throws -> String {
        guard var url = URL(string: normalizeThreadsURL(urlString)) else {
            throw ThreadsDownloaderError.invalidURL
        }

        if !url.path.hasSuffix("/embed") {
            url.append(path: "embed")
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw ThreadsDownloaderError.requestFailed
        }

        return html
    }

    private func normalizeThreadsURL(_ rawURL: String) -> String {
        guard var components = URLComponents(string: rawURL) else { return rawURL }
        components.query = nil
        components.fragment = nil
        if !components.path.hasSuffix("/") {
            components.path += "/"
        }
        return components.url?.absoluteString ?? rawURL
    }

    private func extractMedia(from html: String) throws -> DownloadKind {
        let videoURLs = deduplicate(
            allMatches(in: html, pattern: #"https?://[^"\s]+\.mp4[^"\s]*"#)
                .map(decodeEscapedURL)
                .filter { $0.hasPrefix("http") && isThreadsCDNURL($0) }
        )

        if let firstVideo = videoURLs.first {
            return .video(url: firstVideo)
        }

        let imageURLs = deduplicate(
            allMatches(in: html, pattern: #"https?://[^"\s]+\.(?:jpg|jpeg|png|webp)[^"\s]*"#)
                .map(decodeEscapedURL)
                .filter { isLikelyPostImageURL($0) }
        )

        if !imageURLs.isEmpty {
            return .photo(urls: imageURLs)
        }

        throw ThreadsDownloaderError.noMediaFound
    }

    private func isThreadsCDNURL(_ value: String) -> Bool {
        guard let host = URL(string: value)?.host?.lowercased() else { return false }
        return host.contains("cdninstagram") || host.contains("fbcdn") || host.contains("scontent")
    }

    private func isLikelyPostImageURL(_ value: String) -> Bool {
        guard value.hasPrefix("http"), isThreadsCDNURL(value) else { return false }

        let lower = value.lowercased()

        if lower.contains("profile_pic") || lower.contains("s100x100") || lower.contains("_n.jpg?stp=dst-jpg_s") {
            return false
        }

        if lower.contains("t51.82787-15") || lower.contains("t51.2885-15") || lower.contains("ig_cache_key=") {
            return true
        }

        return true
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
            throw ThreadsDownloaderError.downloadFailed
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
        request.setValue("https://www.threads.com/", forHTTPHeaderField: "Referer")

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
            throw ThreadsDownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: ThreadsDownloaderError.saveFailed)
                }
            }
        }
    }

    private func saveToPhotoLibrary(imageFileURLs: [URL]) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw ThreadsDownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: ThreadsDownloaderError.saveFailed)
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
            let groupIndex = match.numberOfRanges > 1 ? 1 : 0
            guard let outputRange = Range(match.range(at: groupIndex), in: text) else { continue }
            output.append(String(text[outputRange]))
        }
        return output
    }

    private func decodeEscapedURL(_ rawValue: String) -> String {
        rawValue
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private func deduplicate(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var output: [String] = []
        for value in values where !seen.contains(value) {
            seen.insert(value)
            output.append(value)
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

private enum ThreadsDownloaderError: LocalizedError {
    case invalidURL
    case requestFailed
    case noMediaFound
    case downloadFailed
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid Threads URL."
        case .requestFailed:
            return "Could not load Threads embed data."
        case .noMediaFound:
            return "Could not detect video/photo media from this post."
        case .downloadFailed:
            return "Download failed. Try again with another public Threads link."
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The download completed but saving to Photos failed."
        }
    }
}

#Preview {
    ThreadsDownloaderView()
}
