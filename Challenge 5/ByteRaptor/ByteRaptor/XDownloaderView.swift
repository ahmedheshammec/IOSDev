import SwiftUI
import Photos
import UIKit

struct XDownloaderView: View {
    @Environment(\.colorScheme) private var colorScheme

    private enum DownloadKind {
        case video(url: String)
        case photo(urls: [String])
    }

    @State private var linkInput = ""
    @State private var statusMessage = "Paste an X post link, then tap Download."
    @State private var isDownloading = false
    @State private var downloadProgress: Double?
    @State private var showAlert = false
    @State private var alertMessage = ""

    var body: some View {
        VStack(spacing: 14) {
            Image("x")
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                .frame(width: 56, height: 56)

            Text("X")
                .font(.title2.bold())

            Text("Video / Photo Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste X post link", text: $linkInput)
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
        .navigationTitle("X")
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
            presentError("Please enter an X URL.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "X", platform: "X")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Fetching media info..."
            let media = try await resolveMedia(from: input)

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
                    throw XDownloaderError.downloadFailed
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

    private func resolveMedia(from rawInput: String) async throws -> DownloadKind {
        let candidates = buildMetadataCandidateURLs(from: rawInput)
        guard !candidates.isEmpty else {
            throw XDownloaderError.invalidURL
        }

        for (index, url) in candidates.enumerated() {
            statusMessage = "Fetching media info (\(index + 1)/\(candidates.count))..."
            guard let html = try await fetchHTML(from: url) else {
                continue
            }
            if let media = extractMediaIfAvailable(from: html) {
                return media
            }
        }

        throw XDownloaderError.noMediaFound
    }

    private func fetchHTML(from url: URL) async throws -> String? {

        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.setValue(metadataUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<400).contains(httpResponse.statusCode),
                  let html = String(data: data, encoding: .utf8) else {
                return nil
            }
            return html
        } catch {
            return nil
        }
    }

    private func buildMetadataCandidateURLs(from raw: String) -> [URL] {
        var output: [URL] = []
        var seen = Set<String>()
        guard var components = URLComponents(string: raw) else { return [] }
        components.query = nil
        components.fragment = nil

        func append(_ value: String) {
            guard let url = URL(string: value), !seen.contains(url.absoluteString) else { return }
            seen.insert(url.absoluteString)
            output.append(url)
        }

        if let statusID = extractStatusID(from: raw) {
            append("https://fxtwitter.com/i/status/\(statusID)")
            append("https://vxtwitter.com/i/status/\(statusID)")
            append("https://fixupx.com/i/status/\(statusID)")
        }

        if let host = components.host?.lowercased(),
           host == "x.com" || host == "www.x.com" || host == "twitter.com" || host == "www.twitter.com" || host == "mobile.twitter.com",
           let currentPath = components.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            append("https://fxtwitter.com\(currentPath)")
            append("https://vxtwitter.com\(currentPath)")
            append("https://fixupx.com\(currentPath)")
        }

        return output
    }

    private func extractStatusID(from text: String) -> String? {
        let patterns = [
            #"/status/(\d+)"#,
            #"statuses/(\d+)"#
        ]

        for pattern in patterns {
            if let value = firstMatchGroup(in: text, pattern: pattern) {
                return value
            }
        }

        return nil
    }

    private func extractMediaIfAvailable(from html: String) -> DownloadKind? {
        let videoPatterns = [
            #"<meta[^>]+(?:property|name)=['"]og:video['"][^>]+content=['"]([^'"]+)['"]"#,
            #"<meta[^>]+content=['"]([^'"]+)['"][^>]+(?:property|name)=['"]og:video['"]"#,
            #"<meta[^>]+(?:property|name)=['"]twitter:player:stream['"][^>]+content=['"]([^'"]+)['"]"#,
            #"<meta[^>]+content=['"]([^'"]+)['"][^>]+(?:property|name)=['"]twitter:player:stream['"]"#
        ]

        let imagePatterns = [
            #"<meta[^>]+(?:property|name)=['"]og:image['"][^>]+content=['"]([^'"]+)['"]"#,
            #"<meta[^>]+content=['"]([^'"]+)['"][^>]+(?:property|name)=['"]og:image['"]"#,
            #"<meta[^>]+(?:property|name)=['"]twitter:image['"][^>]+content=['"]([^'"]+)['"]"#,
            #"<meta[^>]+content=['"]([^'"]+)['"][^>]+(?:property|name)=['"]twitter:image['"]"#
        ]

        let videoURLs = deduplicate(
            videoPatterns.flatMap { allMatches(in: html, pattern: $0) }
                .map(decodeEscapedURL)
                .filter { $0.hasPrefix("http") && $0.lowercased().contains(".mp4") }
        )

        if let firstVideo = videoURLs.first {
            return .video(url: firstVideo)
        }

        let imageURLs = deduplicate(
            imagePatterns.flatMap { allMatches(in: html, pattern: $0) }
                .map(decodeEscapedURL)
                .filter { isLikelyXImageURL($0) }
        )

        if !imageURLs.isEmpty {
            return .photo(urls: imageURLs)
        }

        return nil
    }

    private func isLikelyXImageURL(_ value: String) -> Bool {
        guard value.hasPrefix("http") else { return false }
        let lower = value.lowercased()

        if lower == "0" {
            return false
        }

        guard let host = URL(string: value)?.host?.lowercased() else { return false }
        return host.contains("pbs.twimg.com") || host.contains("twimg.com")
    }

    private func firstMatchGroup(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let outputRange = Range(match.range(at: 1), in: text) else {
            return nil
        }

        return String(text[outputRange])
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
            throw XDownloaderError.downloadFailed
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
        request.setValue("https://fxtwitter.com/", forHTTPHeaderField: "Referer")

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

    private func saveToPhotoLibrary(videoFileURL: URL) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw XDownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: XDownloaderError.saveFailed)
                }
            }
        }
    }

    private func saveToPhotoLibrary(imageFileURLs: [URL]) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw XDownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: XDownloaderError.saveFailed)
                }
            }
        }
    }

    private func seedTimestamp() -> String {
        String(Int(Date().timeIntervalSince1970))
    }

    private var metadataUserAgent: String {
        "curl/8.7.1"
    }

    private func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

private enum XDownloaderError: LocalizedError {
    case invalidURL
    case requestFailed
    case noMediaFound
    case downloadFailed
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid X URL."
        case .requestFailed:
            return "Could not load X media metadata."
        case .noMediaFound:
            return "Could not detect video/photo media from this post."
        case .downloadFailed:
            return "Download failed. Try another public post link."
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The download completed but saving to Photos failed."
        }
    }
}

#Preview {
    XDownloaderView()
}
