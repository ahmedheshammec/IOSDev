//
//  ContentView.swift
//  TTP
//
//  Created by Ahmed Hesham on 11/02/2026.
//

import SwiftUI
import Photos
import UIKit

struct TikTokDownloaderView: View {
    private enum DownloadMode {
        case `public`
        case `private`
    }

    private struct PublicMediaCandidates {
        var videoURLs: [String] = []
        var imageURLs: [String] = []
        var isPhotoPost = false
    }

    @State private var linkInput = ""
    @State private var statusMessage = "Paste a TikTok link, then tap Download."
    @State private var isDownloading = false
    @State private var downloadProgress: Double?
    @State private var activeMode: DownloadMode?
    @State private var showAlert = false
    @State private var alertMessage = ""

    private let rapidAPIHost = "tiktok-private1.p.rapidapi.com"
    @AppStorage("tiktokRapidAPIKey")
    private var rapidAPIKey = "a47a8e2a40msh8589f626b9c1e18p12b28ajsn8b34e38dde17"

    var body: some View {
        VStack(spacing: 14) {
            Image("tik-tok")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)

            Text("TTP")
                .font(.title2.bold())

            Text("TikTok Private Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste TikTok link or video ID", text: $linkInput)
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

            HStack(spacing: 12) {
                Button(action: startPublicDownload) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle")
                        Text(activeMode == .public && isDownloading ? "Downloading..." : "Download Public")
                    }
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .offset(x: -5)
                .disabled(isDownloading || linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button(action: startPrivateDownload) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text(activeMode == .private && isDownloading ? "Downloading..." : "Download Private")
                    }
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .offset(x: 5)
                .disabled(isDownloading || linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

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
        .navigationTitle("TikTok")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink {
                    TikTokAPISettingsView()
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("RapidAPI settings")
            }
        }
        .alert("Error", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            presentError("Clipboard is empty.")
            return
        }
        linkInput = text
        statusMessage = "Link pasted from clipboard."
    }

    private func startPrivateDownload() {
        guard !isDownloading else { return }
        activeMode = .private
        Task {
            await runPrivateDownload()
        }
    }

    private func startPublicDownload() {
        guard !isDownloading else { return }
        activeMode = .public
        Task {
            await runPublicDownload()
        }
    }

    @MainActor
    private func runPrivateDownload() async {
        let input = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            presentError("Please enter a TikTok link or video ID.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "TikTok", platform: "TikTok")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Resolving link for private download..."
            let resolved = await resolveShareURL(input)

            guard let videoID = extractVideoID(from: resolved) else {
                throw DownloaderError.invalidVideoID
            }

            statusMessage = "Fetching video metadata..."
            let payload = try await fetchAweme(videoID: videoID)
            let candidates = getURLCandidates(from: payload)

            guard !candidates.isEmpty else {
                throw DownloaderError.noPlayableURLs
            }

            statusMessage = "Downloading video..."
            let localVideoURL = try await downloadFirstWorkingURL(
                candidates,
                statusPrefix: "Downloading video…"
            )

            statusMessage = "Saving to gallery..."
            if #available(iOS 16.2, *) {
                LiveActivityManager.shared.update(progress: 0.97, status: "Saving…", phase: .saving)
            }
            try await saveToPhotoLibrary(videoFileURL: localVideoURL)
            if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
            statusMessage = "Done. Video saved to Photos."
        } catch {
            let message = error.localizedDescription
            statusMessage = "Failed: \(message)"
            if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: false) }
            presentError(message)
        }
    }

    @MainActor
    private func runPublicDownload() async {
        let input = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            presentError("Please enter a TikTok link or video ID.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "TikTok", platform: "TikTok")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Resolving link for public download..."
            let resolved = await resolveShareURL(input)
            let videoID = extractVideoID(from: resolved)

            statusMessage = "Finding public media URLs..."
            let media = await fetchPublicMediaCandidates(inputURL: input, resolvedURL: resolved, videoID: videoID)

            if media.isPhotoPost || (media.videoURLs.isEmpty && !media.imageURLs.isEmpty) {
                statusMessage = "Downloading public photos..."
                let imageFiles = try await downloadPublicPhotos(media.imageURLs)
                guard !imageFiles.isEmpty else {
                    throw DownloaderError.noPublicURLs
                }

                statusMessage = "Saving photos to gallery..."
                try await saveToPhotoLibrary(imageFileURLs: imageFiles)
                if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
                statusMessage = "Done. \(imageFiles.count) photo(s) saved to Photos."
                return
            }

            guard !media.videoURLs.isEmpty else {
                throw DownloaderError.noPublicURLs
            }

            statusMessage = "Downloading public video..."
            let localVideoURL = try await downloadFirstWorkingURL(
                media.videoURLs,
                statusPrefix: "Downloading public video…"
            )

            statusMessage = "Saving to gallery..."
            if #available(iOS 16.2, *) {
                LiveActivityManager.shared.update(progress: 0.97, status: "Saving…", phase: .saving)
            }
            try await saveToPhotoLibrary(videoFileURL: localVideoURL)
            if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: true) }
            statusMessage = "Done. Video saved to Photos."
        } catch {
            let message = error.localizedDescription
            statusMessage = "Failed: \(message)"
            if #available(iOS 16.2, *) { LiveActivityManager.shared.end(success: false) }
            presentError(message)
        }
    }

    private func resolveShareURL(_ value: String) async -> String {
        guard value.lowercased().hasPrefix("http"),
              let url = URL(string: value) else {
            return value
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return response.url?.absoluteString ?? value
        } catch {
            return value
        }
    }

    private func extractVideoID(from text: String) -> String? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.range(of: #"^\d+$"#, options: .regularExpression) != nil {
            return clean
        }
        if let id = firstMatchGroup(in: clean, pattern: #"/video/(\d+)"#) {
            return id
        }
        if let id = firstMatchGroup(in: clean, pattern: #"item_id=(\d+)"#) {
            return id
        }
        return nil
    }

    private func firstMatchGroup(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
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

    private func fetchAweme(videoID: String) async throws -> AwemePayload {
        guard let url = URL(string: "https://\(rapidAPIHost)/post/\(videoID)") else {
            throw DownloaderError.invalidRequest
        }
        var request = URLRequest(url: url)
        request.setValue(rapidAPIHost, forHTTPHeaderField: "x-rapidapi-host")
        request.setValue(rapidAPIKey, forHTTPHeaderField: "x-rapidapi-key")
        request.timeoutInterval = 30

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DownloaderError.networkFailure
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw DownloaderError.rapidAPIStatus(httpResponse.statusCode)
        }

        do {
            return try JSONDecoder().decode(AwemePayload.self, from: data)
        } catch {
            throw DownloaderError.invalidResponse
        }
    }

    private func getURLCandidates(from payload: AwemePayload) -> [String] {
        let video = payload.aweme_detail?.video
        let orderedLists: [[String]] = [
            video?.play_addr_h264?.url_list ?? [],
            video?.play_addr?.url_list ?? [],
            video?.download_addr?.url_list ?? []
        ]

        var seen = Set<String>()
        var output: [String] = []
        for list in orderedLists {
            for url in list where !seen.contains(url) {
                seen.insert(url)
                output.append(url)
            }
        }
        return output
    }

    private func downloadFirstWorkingURL(_ urls: [String], statusPrefix: String) async throws -> URL {
        let filePrefix = "video_\(Int(Date().timeIntervalSince1970))"
        for candidate in urls {
            if let localURL = try await attemptDownload(
                urlString: candidate,
                filePrefix: filePrefix,
                defaultExtension: "mp4",
                onProgress: { progress in
                    downloadProgress = progress
                    let msg = "\(statusPrefix) \(Int(progress * 100))%"
                    statusMessage = msg
                    if #available(iOS 16.2, *) {
                        LiveActivityManager.shared.update(progress: progress, status: msg)
                    }
                }
            ) {
                return localURL
            }
        }
        throw DownloaderError.allDownloadsFailed
    }

    private func downloadPublicPhotos(_ urls: [String]) async throws -> [URL] {
        var output: [URL] = []
        var seen = Set<String>()
        let epoch = Int(Date().timeIntervalSince1970)
        let total = Double(max(urls.count, 1))

        for (index, candidate) in urls.enumerated() where !seen.contains(candidate) {
            seen.insert(candidate)
            let filePrefix = index == 0 ? "photo_\(epoch)" : "photo_\(epoch)_\(index)"
            if let localURL = try await attemptDownload(
                urlString: candidate,
                filePrefix: filePrefix,
                defaultExtension: "jpg",
                onProgress: { progress in
                    let overall = (Double(index) + progress) / total
                    downloadProgress = overall
                    statusMessage = "Downloading public photos... \(Int(overall * 100))%"
                }
            ) {
                output.append(localURL)
            }
        }

        return output
    }

    private func attemptDownload(
        urlString: String,
        filePrefix: String,
        defaultExtension: String,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> URL? {
        guard let remoteURL = URL(string: urlString) else {
            return nil
        }

        var request = URLRequest(url: remoteURL)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 90

        do {
            onProgress?(0)
            let (tempURL, response) = try await performProgressDownload(request: request, onProgress: onProgress)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<300).contains(httpResponse.statusCode) else {
                return nil
            }

            let fileExtension = inferFileExtension(from: remoteURL, response: response, defaultExtension: defaultExtension)
            let outputURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(filePrefix).\(fileExtension)")

            try? FileManager.default.removeItem(at: outputURL)
            try FileManager.default.moveItem(at: tempURL, to: outputURL)

            let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
            let size = attrs[.size] as? NSNumber
            guard let bytes = size?.intValue, bytes > 0 else {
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
            if mime.contains("webm") { return "webm" }
            if mime.contains("matroska") { return "mkv" }
            if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
            if mime.contains("png") { return "png" }
            if mime.contains("webp") { return "webp" }
        }

        return defaultExtension
    }

    private func fetchPublicMediaCandidates(inputURL: String, resolvedURL: String, videoID: String?) async -> PublicMediaCandidates {
        let parserFromResolved = await fetchPublicParserMedia(sourceURL: resolvedURL)
        let parserFromInput = await fetchPublicParserMedia(sourceURL: inputURL)
        let parserImageURLs = deduplicate(parserFromResolved.imageURLs + parserFromInput.imageURLs)
        let parserSaysPhotoPost = parserFromResolved.isPhotoPost || parserFromInput.isPhotoPost

        // For photo posts, parser "images" is the cleanest source and avoids unrelated page assets.
        if parserSaysPhotoPost && !parserImageURLs.isEmpty {
            return PublicMediaCandidates(videoURLs: [], imageURLs: parserImageURLs, isPhotoPost: true)
        }

        var pageURLs: [String] = [resolvedURL]
        var discoveredIDs = Set<String>()
        if let videoID { discoveredIDs.insert(videoID) }

        var seenPages = Set<String>()
        var media = PublicMediaCandidates()
        var seenVideoCandidates = Set<String>()
        var seenImageCandidates = Set<String>()

        for pageURL in pageURLs where !seenPages.contains(pageURL) {
            seenPages.insert(pageURL)
            guard let html = await fetchHTML(urlString: pageURL) else { continue }

            if let htmlID = extractPossibleVideoID(from: html) {
                discoveredIDs.insert(htmlID)
                pageURLs.append("https://www.tiktok.com/@_/video/\(htmlID)")
                pageURLs.append("https://www.tiktok.com/embed/v2/\(htmlID)")
            }

            for url in extractVideoURLs(from: html) where !seenVideoCandidates.contains(url) {
                seenVideoCandidates.insert(url)
                media.videoURLs.append(url)
            }

            // Intentionally skip generic HTML image scraping; it often includes avatar/cover assets.
        }

        for id in discoveredIDs {
            let endpointMedia = await fetchTikTokItemDetailMedia(videoID: id)
            for url in endpointMedia.videoURLs where !seenVideoCandidates.contains(url) {
                seenVideoCandidates.insert(url)
                media.videoURLs.append(url)
            }
            for url in endpointMedia.imageURLs where !seenImageCandidates.contains(url) {
                seenImageCandidates.insert(url)
                media.imageURLs.append(url)
            }
        }

        let parserMedia = [parserFromResolved, parserFromInput]
        for result in parserMedia {
            media.isPhotoPost = media.isPhotoPost || result.isPhotoPost
            for url in result.videoURLs where !seenVideoCandidates.contains(url) {
                seenVideoCandidates.insert(url)
                media.videoURLs.append(url)
            }
            if result.isPhotoPost {
                for url in result.imageURLs where !seenImageCandidates.contains(url) {
                    seenImageCandidates.insert(url)
                    media.imageURLs.append(url)
                }
            }
        }

        return media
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

    private func fetchHTML(urlString: String) async -> String? {
        guard let url = URL(string: urlString) else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<400).contains(httpResponse.statusCode) else {
                return nil
            }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func extractVideoURLs(from html: String) -> [String] {
        var urls: [String] = []

        let keyPattern = #""(?:downloadAddr|playAddr|download_url|play_url)":"(https?:\\?/\\?/[^"]+)""#
        let mp4Pattern = #"(https?:\\?/\\?/[^"\\]+\.mp4[^"\\]*)"#

        urls.append(contentsOf: extractRegexGroup(in: html, pattern: keyPattern))
        urls.append(contentsOf: extractRegexGroup(in: html, pattern: mp4Pattern))

        var seen = Set<String>()
        var out: [String] = []
        for raw in urls {
            let value = decodeEscapedURL(raw)
            guard value.hasPrefix("http"), !seen.contains(value) else { continue }
            seen.insert(value)
            out.append(value)
        }
        return out
    }

    private func extractImageURLs(from html: String) -> [String] {
        var urls: [String] = []
        let imagePattern = #"(https?:\\?/\\?/[^"\\]+\.(?:jpg|jpeg|png|webp)[^"\\]*)"#
        urls.append(contentsOf: extractRegexGroup(in: html, pattern: imagePattern))

        var seen = Set<String>()
        var out: [String] = []
        for raw in urls {
            let value = decodeEscapedURL(raw)
            guard value.hasPrefix("http"), !seen.contains(value) else { continue }
            seen.insert(value)
            out.append(value)
        }
        return out
    }

    private func extractRegexGroup(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return []
        }

        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = regex.matches(in: text, options: [], range: range)
        var output: [String] = []
        for match in matches {
            let groupIndex = match.numberOfRanges > 1 ? 1 : 0
            guard let valueRange = Range(match.range(at: groupIndex), in: text) else { continue }
            output.append(String(text[valueRange]))
        }
        return output
    }

    private func decodeEscapedURL(_ text: String) -> String {
        var value = text
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "&amp;", with: "&")

        if (value.hasPrefix("http%3A") || value.hasPrefix("https%3A")),
           let decoded = value.removingPercentEncoding,
           decoded.hasPrefix("http") {
            value = decoded
        }
        return value
    }

    private func extractPossibleVideoID(from html: String) -> String? {
        let patterns = [
            #""itemId":"(\d+)""#,
            #""videoId":"(\d+)""#,
            #""aweme_id":"(\d+)""#
        ]

        for pattern in patterns {
            if let id = firstMatchGroup(in: html, pattern: pattern) {
                return id
            }
        }
        return nil
    }

    private func fetchTikTokItemDetailMedia(videoID: String) async -> PublicMediaCandidates {
        let endpoints = [
            "https://www.tiktok.com/api/item/detail/?itemId=\(videoID)",
            "https://m.tiktok.com/api/item/detail/?itemId=\(videoID)"
        ]

        var seenVideo = Set<String>()
        var seenImage = Set<String>()
        var output = PublicMediaCandidates()

        for endpoint in endpoints {
            guard let url = URL(string: endpoint) else { continue }
            var request = URLRequest(url: url)
            request.timeoutInterval = 25
            request.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
            request.setValue("https://www.tiktok.com/", forHTTPHeaderField: "Referer")

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let httpResponse = response as? HTTPURLResponse,
                      (200..<400).contains(httpResponse.statusCode) else {
                    continue
                }

                let media = extractMediaFromItemDetailResponse(data: data)
                for url in media.videoURLs where !seenVideo.contains(url) {
                    seenVideo.insert(url)
                    output.videoURLs.append(url)
                }
                for url in media.imageURLs where !seenImage.contains(url) {
                    seenImage.insert(url)
                    output.imageURLs.append(url)
                }
            } catch {
                continue
            }
        }

        return output
    }

    private func extractMediaFromItemDetailResponse(data: Data) -> PublicMediaCandidates {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let root = json as? [String: Any] else {
            return PublicMediaCandidates()
        }

        var seenVideo = Set<String>()
        var seenImage = Set<String>()
        var output = PublicMediaCandidates()

        func collect(_ value: Any, keyHint: String?) {
            if let dict = value as? [String: Any] {
                for (key, nestedValue) in dict {
                    collect(nestedValue, keyHint: key.lowercased())
                }
                return
            }

            if let array = value as? [Any] {
                for element in array {
                    collect(element, keyHint: keyHint)
                }
                return
            }

            guard let raw = value as? String else { return }
            let url = decodeEscapedURL(raw)
            guard url.hasPrefix("http") else { return }

            let key = keyHint ?? ""
            let lower = url.lowercased()
            let looksLikeImage = lower.contains(".jpg")
                || lower.contains(".jpeg")
                || lower.contains(".png")
                || lower.contains(".webp")
                || key.contains("image")
                || key.contains("images")
                || key.contains("url_list")
            let looksLikeVideo = lower.contains(".mp4")
                || lower.contains("/video/")
                || lower.contains("mime_type=video")
                || lower.contains("playwm")
                || lower.contains("download")
                || key.contains("playaddr")
                || key.contains("downloadaddr")
                || key.contains("url_list")

            if looksLikeVideo, !seenVideo.contains(url) {
                seenVideo.insert(url)
                output.videoURLs.append(url)
            }
            if looksLikeImage, !seenImage.contains(url) {
                seenImage.insert(url)
                output.imageURLs.append(url)
            }
        }

        collect(root, keyHint: nil)
        return output
    }

    private func fetchPublicParserMedia(sourceURL: String) async -> PublicMediaCandidates {
        guard let encoded = sourceURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.tikwm.com/api/?url=\(encoded)&hd=1") else {
            return PublicMediaCandidates()
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        request.setValue(
            "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
            forHTTPHeaderField: "User-Agent"
        )

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200..<400).contains(httpResponse.statusCode) else {
                return PublicMediaCandidates()
            }
            return extractMediaFromPublicParserResponse(data: data)
        } catch {
            return PublicMediaCandidates()
        }
    }

    private func extractMediaFromPublicParserResponse(data: Data) -> PublicMediaCandidates {
        guard let json = try? JSONSerialization.jsonObject(with: data),
              let root = json as? [String: Any],
              let payload = root["data"] as? [String: Any] else {
            return PublicMediaCandidates()
        }

        var output = PublicMediaCandidates()
        var seenVideo = Set<String>()
        var seenImage = Set<String>()

        let videoKeys = ["play", "wmplay", "hdplay", "download", "nwm_video_url", "wm_video_url"]
        for key in videoKeys {
            guard let value = payload[key] as? String else { continue }
            let url = decodeEscapedURL(value)
            guard url.hasPrefix("http"), !seenVideo.contains(url) else { continue }
            seenVideo.insert(url)
            output.videoURLs.append(url)
        }

        if let images = payload["images"] as? [String] {
            for value in images {
                let url = decodeEscapedURL(value)
                guard url.hasPrefix("http"), !seenImage.contains(url) else { continue }
                seenImage.insert(url)
                output.imageURLs.append(url)
            }
        }

        if let imagePosts = payload["image_post_info"] as? [String: Any],
           let imageList = imagePosts["images"] as? [[String: Any]] {
            output.isPhotoPost = true
            for image in imageList {
                if let urlList = image["url_list"] as? [String] {
                    for value in urlList {
                        let url = decodeEscapedURL(value)
                        guard url.hasPrefix("http"), !seenImage.contains(url) else { continue }
                        seenImage.insert(url)
                        output.imageURLs.append(url)
                    }
                }
            }
        }

        if let duration = payload["duration"] as? Int, duration == 0, !output.imageURLs.isEmpty {
            output.isPhotoPost = true
        }

        return output
    }

    private func saveToPhotoLibrary(videoFileURL: URL) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw DownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: DownloaderError.saveFailed)
                }
            }
        }
    }

    private func saveToPhotoLibrary(imageFileURLs: [URL]) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw DownloaderError.photoAccessDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                for fileURL in imageFileURLs {
                    let request = PHAssetCreationRequest.forAsset()
                    let options = PHAssetResourceCreationOptions()
                    options.originalFilename = fileURL.lastPathComponent
                    request.addResource(with: .photo, fileURL: fileURL, options: options)
                }
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: DownloaderError.saveFailed)
                }
            }
        }
    }

    private func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

private struct AwemePayload: Decodable {
    let aweme_detail: AwemeDetail?
}

private struct AwemeDetail: Decodable {
    let video: Video?
}

private struct Video: Decodable {
    let play_addr_h264: URLList?
    let play_addr: URLList?
    let download_addr: URLList?
}

private struct URLList: Decodable {
    let url_list: [String]?
}

private enum DownloaderError: LocalizedError {
    case invalidVideoID
    case invalidRequest
    case networkFailure
    case rapidAPIStatus(Int)
    case invalidResponse
    case noPlayableURLs
    case noPublicURLs
    case allDownloadsFailed
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidVideoID:
            return "Could not extract a video ID from this input."
        case .invalidRequest:
            return "Could not build the request URL."
        case .networkFailure:
            return "No valid network response received."
        case .rapidAPIStatus(let code):
            if code == 429 {
                return """
                💀 The API gods are angry.
                Fetch a new API Key here and restore balance:
                https://rapidapi.com/congco88/api/tiktok-private1
                """
            }
            return "RapidAPI request failed with status \(code)."
        case .invalidResponse:
            return "RapidAPI response format is not valid."
        case .noPlayableURLs:
            return "No playable URLs found in the response."
        case .noPublicURLs:
            return "Could not find direct public media URLs from this link."
        case .allDownloadsFailed:
            return "All download attempts failed. URLs may be expired."
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The video downloaded but could not be saved."
        }
    }
}

private struct TikTokAPISettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("tiktokRapidAPIKey")
    private var rapidAPIKey = "a47a8e2a40msh8589f626b9c1e18p12b28ajsn8b34e38dde17"
    @State private var draftKey = ""

    var body: some View {
        Form {
            Section("RapidAPI Key") {
                TextField("Paste your RapidAPI key", text: $draftKey, axis: .vertical)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .font(.system(.body, design: .monospaced))
            }

            Section {
                Button("Save") {
                    rapidAPIKey = draftKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .disabled(draftKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("RapidAPI Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            draftKey = rapidAPIKey
        }
    }
}

struct TikTokDownloaderView_Previews: PreviewProvider {
    static var previews: some View {
        TikTokDownloaderView()
    }
}
