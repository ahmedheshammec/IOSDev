//
//  ContentView.swift
//  FB Down
//
//  Created by Ahmed Hesham on 13/02/2026.
//

import SwiftUI
import Photos
import UIKit

struct FacebookDownloaderView: View {
    @State private var linkInput = ""
    @State private var statusMessage = "Paste a Facebook video link, then tap Download."
    @State private var isDownloading = false
    @State private var downloadProgress: Double?
    @State private var showAlert = false
    @State private var alertMessage = ""

    private let apiURL = URL(string: "https://v3.fdownloader.net/api/ajaxSearch")!
    private let baseURL = URL(string: "https://fdownloader.net")!

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "f.cursive.circle.fill")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)
                .foregroundStyle(Color.blue)

            Text("FB Down")
                .font(.title2.bold())

            Text("Facebook Video Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste Facebook video link", text: $linkInput)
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
            presentError("Please enter a Facebook video URL.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: "Facebook", platform: "Facebook")
        }
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Resolving link..."
            let resolvedURL = await resolveShareURL(input)

            statusMessage = "Fetching dynamic tokens..."
            let tokens = try await fetchDynamicTokens()

            statusMessage = "Fetching video info..."
            let candidates = try await fetchDownloadCandidates(facebookURL: resolvedURL, tokens: tokens)
            guard let best = candidates.first else {
                throw DownloaderError.noDownloadLinks
            }

            statusMessage = "Downloading video..."
            let localVideoURL = try await downloadVideo(
                from: best,
                onProgress: { progress in
                    downloadProgress = progress
                    let msg = "Downloading video… \(Int(progress * 100))%"
                    statusMessage = msg
                    if #available(iOS 16.2, *) {
                        LiveActivityManager.shared.update(progress: progress, status: msg)
                    }
                }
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
        request.httpMethod = "HEAD"
        request.timeoutInterval = 15
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            return response.url?.absoluteString ?? value
        } catch {
            // Some servers reject HEAD; fallback to a tiny GET that still follows redirects.
            var fallback = URLRequest(url: url)
            fallback.httpMethod = "GET"
            fallback.timeoutInterval = 15
            fallback.setValue("bytes=0-0", forHTTPHeaderField: "Range")
            fallback.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            do {
                let (_, response) = try await URLSession.shared.data(for: fallback)
                return response.url?.absoluteString ?? value
            } catch {
                return value
            }
        }
    }

    private func fetchDynamicTokens() async throws -> DynamicTokens {
        var request = URLRequest(url: baseURL)
        request.timeoutInterval = 30
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.5", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw DownloaderError.tokenFetchFailed
        }

        let kExpPatterns = [
            #"k_exp["']?\s*[:=]\s*["']?(\d+)["']?"#,
            #""k_exp"\s*:\s*"?(\d+)"?"#,
            #"k_exp\s*=\s*["']?(\d+)["']?"#
        ]

        let kTokenPatterns = [
            #"k_token["']?\s*[:=]\s*["']?([a-f0-9]{32,})["']?"#,
            #""k_token"\s*:\s*"([a-f0-9]{32,})""#,
            #"k_token\s*=\s*["']([a-f0-9]{32,})["']"#
        ]

        let cfTokenPatterns = [
            #"cftoken["']?\s*[:=]\s*["']?([0-9A-Za-z._-]{50,})["']?"#,
            #""cftoken"\s*:\s*"([0-9A-Za-z._-]{50,})""#,
            #"cftoken\s*=\s*["']([0-9A-Za-z._-]{50,})["']"#,
            #"cf_token["']?\s*[:=]\s*["']?([0-9A-Za-z._-]{50,})["']?"#,
            #"cloudflare["']?\s*[:=]\s*["']?([0-9A-Za-z._-]{50,})["']?"#,
            #"token["']?\s*[:=]\s*["']?([0-9A-Za-z._-]{100,})["']?"#,
            #"["']([0-9A-Za-z._-]{200,})["']"#
        ]

        let kExp = firstMatch(in: html, patterns: kExpPatterns)
        let kToken = firstMatch(in: html, patterns: kTokenPatterns)

        let allCfTokens = cfTokenPatterns.flatMap { allMatches(in: html, pattern: $0) }
        let cfToken = allCfTokens.max(by: { $0.count < $1.count })

        guard let kExp, let kToken else {
            throw DownloaderError.tokenFetchFailed
        }

        let validCFToken: String?
        if let cfToken, cfToken.count > 50 {
            validCFToken = cfToken
        } else {
            validCFToken = nil
        }

        return DynamicTokens(kExp: kExp, kToken: kToken, cfToken: validCFToken)
    }

    private func fetchDownloadCandidates(facebookURL: String, tokens: DynamicTokens) async throws -> [DownloadCandidate] {
        var bodyFields: [String: String] = [
            "k_exp": tokens.kExp,
            "k_token": tokens.kToken,
            "q": facebookURL,
            "lang": "en",
            "web": "fdownloader.net",
            "v": "v2",
            "w": ""
        ]

        if let cfToken = tokens.cfToken, !cfToken.isEmpty {
            bodyFields["cftoken"] = cfToken
        }

        var request = URLRequest(url: apiURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue(baseURL.absoluteString, forHTTPHeaderField: "Origin")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("\(baseURL.absoluteString)/", forHTTPHeaderField: "Referer")
        request.httpBody = formURLEncodedBody(from: bodyFields)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode) else {
            throw DownloaderError.requestFailed
        }

        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let json else {
            throw DownloaderError.invalidResponse
        }

        guard let status = json["status"] as? String,
              status == "ok",
              let html = json["data"] as? String else {
            let message = (json["mess"] as? String) ?? "Unknown error"
            throw DownloaderError.apiError(message)
        }

        let links = allMatches(in: html, pattern: #"href=\"(https://dl\.snapcdn\.app/download[^\"]+)\""#)
        let qualities = allMatches(in: html, pattern: #"<td class=\"video-quality\">([^<]+)</td>"#)

        var candidates: [DownloadCandidate] = []
        for (index, rawLink) in links.enumerated() {
            let quality = index < qualities.count ? qualities[index].trimmingCharacters(in: .whitespacesAndNewlines) : "Unknown"
            let decodedLink = rawLink.replacingOccurrences(of: "&amp;", with: "&")
            candidates.append(DownloadCandidate(urlString: decodedLink, quality: quality))
        }

        return candidates
    }

    private func downloadVideo(
        from candidate: DownloadCandidate,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> URL {
        guard let remoteURL = URL(string: candidate.urlString) else {
            throw DownloaderError.invalidDownloadURL
        }

        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 120
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        onProgress?(0)
        let (tempURL, response) = try await performProgressDownload(request: request, onProgress: onProgress)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw DownloaderError.downloadFailed
        }

        let fileExtension = inferFileExtension(from: remoteURL, response: response)
        let filename = "video_\(seedTimestamp()).\(fileExtension)"
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        try? FileManager.default.removeItem(at: outputURL)
        try FileManager.default.moveItem(at: tempURL, to: outputURL)

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        guard let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 0 else {
            try? FileManager.default.removeItem(at: outputURL)
            throw DownloaderError.downloadFailed
        }

        return outputURL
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

    private var userAgent: String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"
    }

    private func firstMatch(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            if let match = firstMatch(in: text, pattern: pattern) {
                return match
            }
        }
        return nil
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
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

    private func formURLEncodedBody(from fields: [String: String]) -> Data? {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let body = fields
            .map { key, value in
                let encodedKey = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let encodedValue = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
                return "\(encodedKey)=\(encodedValue)"
            }
            .joined(separator: "&")

        return body.data(using: .utf8)
    }

    private func inferFileExtension(from remoteURL: URL, response: URLResponse?) -> String {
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
        }

        return "mp4"
    }

    private func sanitizedFilenameSegment(_ value: String) -> String {
        let cleaned = value.replacingOccurrences(of: #"[^A-Za-z0-9_\-.]"#, with: "_", options: .regularExpression)
        let compact = cleaned.replacingOccurrences(of: #"_+"#, with: "_", options: .regularExpression)
        return compact.isEmpty ? "unknown" : compact
    }

    private func seedTimestamp() -> String {
        String(Int(Date().timeIntervalSince1970))
    }

    private func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

private struct DynamicTokens {
    let kExp: String
    let kToken: String
    let cfToken: String?
}

private struct DownloadCandidate {
    let urlString: String
    let quality: String
}

private enum DownloaderError: LocalizedError {
    case tokenFetchFailed
    case requestFailed
    case invalidResponse
    case apiError(String)
    case noDownloadLinks
    case invalidDownloadURL
    case downloadFailed
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .tokenFetchFailed:
            return "Could not fetch dynamic tokens from the server."
        case .requestFailed:
            return "The downloader request failed."
        case .invalidResponse:
            return "Downloader response format is invalid."
        case .apiError(let message):
            return message
        case .noDownloadLinks:
            return "No downloadable video links were found."
        case .invalidDownloadURL:
            return "The returned download URL is invalid."
        case .downloadFailed:
            return "Video download failed."
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The video downloaded but could not be saved."
        }
    }
}

#Preview {
    ContentView()
}
