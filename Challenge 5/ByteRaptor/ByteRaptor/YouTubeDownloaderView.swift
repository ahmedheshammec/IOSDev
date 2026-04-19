import SwiftUI
import Photos
import UIKit
import CryptoKit
import AVFoundation
import WebKit

struct YouTubeDownloaderView: View {
    private let saveTubeSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieAcceptPolicy = .always
        configuration.httpShouldSetCookies = true
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()
    @State private var saveTubeWebClient = SaveTubeWebClient()

    @State private var linkInput = ""
    @State private var statusMessage = "Paste a YouTube link, then tap Download."
    @State private var isDownloading = false
    @State private var showAlert = false
    @State private var alertMessage = ""
    @State private var availableFormats: [YouTubeFormatOption] = []
    @State private var selectedVideoTitle = ""
    @State private var showQualityPicker = false
    @State private var downloadProgress: Double?

    var body: some View {
        VStack(spacing: 14) {
            Image("youtube")
                .resizable()
                .scaledToFit()
                .frame(width: 56, height: 56)

            Text("YouTube")
                .font(.title2.bold())

            Text("Video Downloader")
                .font(.footnote)
                .foregroundStyle(.secondary)

            HStack(spacing: 8) {
                TextField("Paste YouTube video link", text: $linkInput)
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

            Button(action: startFormatLookup) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(isDownloading ? "Loading..." : "Download")
                }
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(width: 140)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isDownloading || linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if isDownloading {
                VStack(spacing: 8) {
                    ProgressView()
                    if let downloadProgress {
                        VStack(spacing: 6) {
                            ProgressView(value: downloadProgress, total: 1)
                                .progressViewStyle(.linear)
                            Text("\(Int(downloadProgress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: 260)
                    }
                }
            }

            Text(statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .offset(y: -70)
        .padding()
        .navigationTitle("YouTube")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showQualityPicker) {
            NavigationStack {
                List(availableFormats) { format in
                    Button {
                        showQualityPicker = false
                        Task {
                            await downloadSelectedFormat(format)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(format.displayName)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Text(format.detailText)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .navigationTitle("Select Quality")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            showQualityPicker = false
                        }
                    }
                }
                .safeAreaInset(edge: .top) {
                    if !selectedVideoTitle.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(selectedVideoTitle)
                                .font(.headline)
                            Text("Some qualities may be video-only if YouTube does not expose an audio muxed stream.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(.systemBackground))
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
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

    private func startFormatLookup() {
        guard !isDownloading else { return }
        Task {
            await loadAvailableFormats()
        }
    }

    @MainActor
    private func loadAvailableFormats() async {
        let input = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            presentError("Please enter a YouTube video URL.")
            return
        }

        isDownloading = true
        downloadProgress = nil
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        do {
            statusMessage = "Fetching available qualities..."

            // Primary path: call YouTube's InnerTube API directly — no third-party service.
            // Falls back to SaveTube if InnerTube yields no formats.
            let videoID = try extractVideoID(from: input)
            if let innertube = try? await fetchPlayerResponse(videoID: videoID) {
                let formats = buildFormatOptions(from: innertube.response, requiresCookies: innertube.requiresCookies)
                if !formats.isEmpty {
                    selectedVideoTitle = innertube.response.videoDetails?.title ?? ""
                    availableFormats = formats
                    statusMessage = "Select a quality to continue."
                    showQualityPicker = true
                    return
                }
            }

            // Fallback: SaveTube analyze (only provides the format list, not download URLs)
            let saveTubeResult = try await fetchSaveTubeFormats(for: input)
            let formats = buildFormatOptions(from: saveTubeResult)
            guard !formats.isEmpty else { throw YouTubeDownloaderError.noFormatsFound }
            selectedVideoTitle = saveTubeResult.title
            availableFormats = formats
            statusMessage = "Select a quality to continue."
            showQualityPicker = true
        } catch {
            let message = error.localizedDescription
            statusMessage = "Failed: \(message)"
            presentError(message)
        }
    }

    @MainActor
    private func downloadSelectedFormat(_ format: YouTubeFormatOption) async {
        isDownloading = true
        downloadProgress = nil
        defer {
            isDownloading = false
            downloadProgress = nil
        }

        let filePrefix = preferredVideoFilePrefix()
        let label = format.displayName

        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.start(title: selectedVideoTitle, platform: "YouTube")
        }

        do {
            let localVideoURL: URL

            if let directURL = format.url {
                // InnerTube gave us a direct stream URL.
                if let audioURLString = format.audioURL, let audioExt = format.audioFileExtension {
                    // Video-only adaptive stream — download video + audio then merge.
                    statusMessage = "Downloading \(label) (video)..."
                    let videoFile = try await downloadMedia(
                        from: directURL,
                        filePrefix: "\(filePrefix)_v",
                        defaultExtension: format.fileExtension,
                        useCookies: format.requiresCookies,
                        onProgress: { p in
                            downloadProgress = p * 0.45
                            let msg = "Downloading \(label) video… \(Int(p * 100))%"
                            statusMessage = msg
                            if #available(iOS 16.2, *) {
                                LiveActivityManager.shared.update(progress: p * 0.45, status: msg)
                            }
                        }
                    )
                    statusMessage = "Downloading audio..."
                    let audioFile = try await downloadMedia(
                        from: audioURLString,
                        filePrefix: "\(filePrefix)_a",
                        defaultExtension: audioExt,
                        useCookies: format.requiresCookies,
                        onProgress: { p in
                            let combined = 0.45 + p * 0.45
                            downloadProgress = combined
                            let msg = "Downloading audio… \(Int(p * 100))%"
                            statusMessage = msg
                            if #available(iOS 16.2, *) {
                                LiveActivityManager.shared.update(progress: combined, status: msg)
                            }
                        }
                    )
                    downloadProgress = 0.9
                    statusMessage = "Merging video and audio..."
                    if #available(iOS 16.2, *) {
                        LiveActivityManager.shared.update(progress: 0.9, status: "Merging video & audio…", phase: .merging)
                    }
                    localVideoURL = try await mergeVideoAndAudio(
                        videoURL: videoFile,
                        audioURL: audioFile,
                        outputFilePrefix: filePrefix,
                        expectedDurationSeconds: format.expectedDurationSeconds
                    )
                } else {
                    // Muxed stream (video + audio together).
                    localVideoURL = try await downloadMedia(
                        from: directURL,
                        filePrefix: filePrefix,
                        defaultExtension: format.fileExtension,
                        useCookies: format.requiresCookies,
                        onProgress: { p in
                            downloadProgress = p
                            let msg = "Downloading \(label)… \(Int(p * 100))%"
                            statusMessage = msg
                            if #available(iOS 16.2, *) {
                                LiveActivityManager.shared.update(progress: p, status: msg)
                            }
                        }
                    )
                }
            } else {
                // No direct URL — fall back to SaveTube get-download-url.
                statusMessage = "Resolving \(label)..."
                let resolvedURL = try await fetchSaveTubeDownloadURL(
                    sourceURL: linkInput.trimmingCharacters(in: .whitespacesAndNewlines),
                    formatID: format.id
                )
                localVideoURL = try await downloadMedia(
                    from: resolvedURL,
                    filePrefix: filePrefix,
                    defaultExtension: format.fileExtension,
                    useCookies: false,
                    onProgress: { p in
                        downloadProgress = p
                        let msg = "Downloading \(label)… \(Int(p * 100))%"
                        statusMessage = msg
                        if #available(iOS 16.2, *) {
                            LiveActivityManager.shared.update(progress: p, status: msg)
                        }
                    }
                )
            }

            downloadProgress = nil
            statusMessage = "Saving to gallery..."
            if #available(iOS 16.2, *) {
                LiveActivityManager.shared.update(progress: 0.97, status: "Saving to Photos…", phase: .saving)
            }
            try await saveToPhotoLibrary(videoFileURL: localVideoURL)
            if #available(iOS 16.2, *) {
                LiveActivityManager.shared.end(success: true)
            }
            statusMessage = "Done. \(label) saved to Photos."
        } catch {
            let message = error.localizedDescription
            statusMessage = "Failed: \(message)"
            if #available(iOS 16.2, *) {
                LiveActivityManager.shared.end(success: false)
            }
            presentError(message)
        }
    }

    private func fetchSaveTubeFormats(for sourceURL: String) async throws -> SaveTubeAnalyzeResponse {
        _ = try await postSaveTube(path: "quick-info", body: ["url": sourceURL], responseType: SaveTubeQuickInfoResponse.self)
        let videoID = try extractVideoID(from: sourceURL)
        let result = try await postSaveTube(
            path: "analyze",
            body: [
                "url": sourceURL,
                "video_id": videoID
            ],
            responseType: SaveTubeAnalyzeResponse.self
        )

        guard result.success else {
            throw YouTubeDownloaderError.serviceFailure(result.message ?? "SaveTube could not analyze this video.")
        }

        return result
    }

    private func fetchSaveTubeDownloadURL(sourceURL: String, formatID: String) async throws -> String {
        let result = try await postSaveTube(
            path: "get-download-url",
            body: [
                "url": sourceURL,
                "formatId": formatID
            ],
            responseType: SaveTubeDownloadURLResponse.self
        )

        guard result.success else {
            throw YouTubeDownloaderError.serviceFailure(result.message ?? "SaveTube could not produce a download URL.")
        }

        guard let downloadURL = result.downloadURL, !downloadURL.isEmpty else {
            throw YouTubeDownloaderError.downloadFailed
        }

        if downloadURL.hasPrefix("http://") || downloadURL.hasPrefix("https://") {
            return downloadURL
        }

        return "https://savetube.us\(downloadURL)"
    }

    private func postSaveTube<T: Decodable>(
        path: String,
        body: [String: String],
        responseType: T.Type
    ) async throws -> T {
        do {
            return try await saveTubeWebClient.postJSON(path: path, body: body, responseType: responseType)
        } catch {
            return try await postSaveTubeViaURLSession(path: path, body: body, responseType: responseType)
        }
    }

    private func postSaveTubeViaURLSession<T: Decodable>(
        path: String,
        body: [String: String],
        responseType: T.Type
    ) async throws -> T {
        guard let url = URL(string: "https://savetube.us/\(path)") else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("https://savetube.us", forHTTPHeaderField: "Origin")
        request.setValue("https://savetube.us/fr/", forHTTPHeaderField: "Referer")
        request.setValue(saveTubeUserAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await saveTubeSession.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        return try JSONDecoder().decode(T.self, from: data)
    }

    private func extractVideoID(from input: String) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil {
            return trimmed
        }

        guard let components = URLComponents(string: trimmed) else {
            throw YouTubeDownloaderError.invalidURL
        }

        if let host = components.host?.lowercased() {
            if host == "youtu.be" || host == "www.youtu.be" {
                let candidate = components.path.split(separator: "/").first.map(String.init) ?? ""
                guard candidate.count == 11 else {
                    throw YouTubeDownloaderError.invalidURL
                }
                return candidate
            }

            if host.contains("youtube.com") {
                if let value = components.queryItems?.first(where: { $0.name == "v" })?.value,
                   value.count == 11 {
                    return value
                }

                let pathParts = components.path.split(separator: "/").map(String.init)
                if let markerIndex = pathParts.firstIndex(where: { $0 == "shorts" || $0 == "embed" || $0 == "live" }),
                   pathParts.indices.contains(markerIndex + 1) {
                    let candidate = pathParts[markerIndex + 1]
                    guard candidate.count == 11 else {
                        throw YouTubeDownloaderError.invalidURL
                    }
                    return candidate
                }
            }
        }

        throw YouTubeDownloaderError.invalidURL
    }

    private func fetchPlayerResponse(videoID: String) async throws -> YouTubeLookupResult {
        var publicLookupFailed = false
        if let publicResult = try? await fetchPlayerResponse(videoID: videoID, useCookies: false) {
            let publicFormats = buildFormatOptions(from: publicResult.response, requiresCookies: false)
            if !publicFormats.isEmpty {
                return publicResult
            }
        } else {
            publicLookupFailed = true
        }

        do {
            let authenticatedResult = try await fetchPlayerResponse(videoID: videoID, useCookies: true)
            let authenticatedFormats = buildFormatOptions(from: authenticatedResult.response, requiresCookies: true)
            guard !authenticatedFormats.isEmpty else {
                if publicLookupFailed {
                    throw YouTubeDownloaderError.authenticatedFormatsUnavailable
                }
                throw YouTubeDownloaderError.noFormatsFound
            }
            return authenticatedResult
        } catch let error as YouTubeDownloaderError {
            if publicLookupFailed,
               case .metadataUnavailable = error {
                throw YouTubeDownloaderError.authenticatedFormatsUnavailable
            }
            throw error
        }
    }

    private func fetchPlayerResponse(videoID: String, useCookies: Bool) async throws -> YouTubeLookupResult {
        let watchHTML = try await fetchWatchHTML(videoID: videoID, useCookies: useCookies)
        let cookies = useCookies ? loadCookieConfiguration() : CookieConfiguration(cookies: [:], headerValue: nil)
        let embeddedResponse = try decodePlayerResponseFromHTML(watchHTML)

        guard let apiKey = firstMatch(in: watchHTML, patterns: [
            #""INNERTUBE_API_KEY":"([^"]+)""#,
            #""innertubeApiKey":"([^"]+)""#
        ]) else {
            if let embeddedResponse {
                let options = buildFormatOptions(from: embeddedResponse, requiresCookies: useCookies)
                if !options.isEmpty {
                    return YouTubeLookupResult(response: embeddedResponse, requiresCookies: useCookies)
                }
            }
            throw YouTubeDownloaderError.metadataUnavailable
        }

        let visitorData = firstMatch(in: watchHTML, patterns: [
            #""VISITOR_DATA":"([^"]+)""#,
            #""visitorData":"([^"]+)""#
        ])

        let playerResponse = try await fetchInnerTubePlayerResponse(
            videoID: videoID,
            apiKey: apiKey,
            visitorData: visitorData,
            cookies: cookies,
            clientProfile: useCookies ? .authenticatedIOS : .anonymousAndroidVR
        )

        let playerFormats = buildFormatOptions(from: playerResponse, requiresCookies: useCookies)
        if !playerFormats.isEmpty {
            return YouTubeLookupResult(response: playerResponse, requiresCookies: useCookies)
        }

        if let embeddedResponse {
            let embeddedFormats = buildFormatOptions(from: embeddedResponse, requiresCookies: useCookies)
            if !embeddedFormats.isEmpty {
                return YouTubeLookupResult(response: embeddedResponse, requiresCookies: useCookies)
            }
        }

        throw YouTubeDownloaderError.noFormatsFound
    }

    private func fetchWatchHTML(videoID: String, useCookies: Bool) async throws -> String {
        guard let url = URL(string: "https://www.youtube.com/watch?v=\(videoID)&bpctr=9999999999&has_verified=1") else {
            throw YouTubeDownloaderError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")

        if useCookies, let cookieHeader = loadCookieConfiguration().headerValue {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        return html
    }

    private func decodePlayerResponseFromHTML(_ html: String) throws -> YouTubePlayerResponse? {
        let markers = [
            "var ytInitialPlayerResponse = ",
            "ytInitialPlayerResponse = "
        ]

        for marker in markers {
            guard let json = extractJSONObject(after: marker, in: html),
                  let data = json.data(using: .utf8) else {
                continue
            }

            return try JSONDecoder().decode(YouTubePlayerResponse.self, from: data)
        }

        return nil
    }

    private func fetchInnerTubePlayerResponse(
        videoID: String,
        apiKey: String,
        visitorData: String?,
        cookies: CookieConfiguration,
        clientProfile: YouTubeClientProfile
    ) async throws -> YouTubePlayerResponse {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?key=\(apiKey)&prettyPrint=false") else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        let body = YouTubePlayerRequest(
            videoId: videoID,
            context: .init(
                client: .init(
                    clientName: clientProfile.clientName,
                    clientVersion: clientProfile.clientVersion,
                    deviceModel: clientProfile.deviceModel,
                    hl: "en",
                    osName: clientProfile.osName,
                    osVersion: clientProfile.osVersion,
                    userAgent: clientProfile.userAgent
                )
            ),
            contentCheckOk: true,
            racyCheckOk: true,
            playbackContext: .init(contentPlaybackContext: .init(html5Preference: "HTML5_PREF_WANTS"))
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(clientProfile.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(clientProfile.headerClientName, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(clientProfile.clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        if let visitorData {
            request.setValue(visitorData, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }

        if let cookieHeader = cookies.headerValue {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        if let auth = sapisidHashAuthorization(from: cookies) {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
            request.setValue("https://www.youtube.com", forHTTPHeaderField: "X-Origin")
        }

        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<400).contains(httpResponse.statusCode) else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        let playerResponse = try JSONDecoder().decode(YouTubePlayerResponse.self, from: data)

        if let status = playerResponse.playabilityStatus?.status,
           status != "OK",
           let reason = playerResponse.playabilityStatus?.reason ?? playerResponse.playabilityStatus?.messages?.first,
           !reason.isEmpty {
            throw YouTubeDownloaderError.playabilityFailure(reason)
        }

        return playerResponse
    }

    private func buildFormatOptions(from response: YouTubePlayerResponse, requiresCookies: Bool) -> [YouTubeFormatOption] {
        let formats = (response.streamingData?.formats ?? []) + (response.streamingData?.adaptiveFormats ?? [])
        let bestAudio = selectBestAudioFormat(from: formats)
        let videoLengthSeconds = response.videoDetails?.lengthSeconds.flatMap(Double.init)
        let mapped = formats.compactMap { format -> YouTubeFormatOption? in
            guard let qualityLabel = format.qualityLabel ?? inferQualityLabel(from: format),
                  let mimeType = format.mimeType,
                  mimeType.contains("video/"),
                  let resolvedURL = format.url else {
                return nil
            }

            let container = inferContainer(from: mimeType)
            let hasAudio = format.hasAudio
            let height = format.height ?? parseHeight(from: qualityLabel) ?? 0
            let bitrate = format.bitrate ?? 0
            let size = format.contentLength.flatMap { Int64($0) }.map(formatByteCount) ?? "Unknown size"
            let willMergeAudio = !hasAudio && bestAudio != nil
            let mediaKind = hasAudio ? "Video + audio" : (willMergeAudio ? "Merged with best audio" : "Video only")
            let fpsText = format.fps.map { "\($0) fps" } ?? nil

            let detailParts = [container.uppercased(), mediaKind, fpsText, size].compactMap { $0 }
            return YouTubeFormatOption(
                id: format.itag.map(String.init) ?? "\(qualityLabel)-\(container)-\(hasAudio)-\(bitrate)",
                url: resolvedURL,
                displayName: qualityLabel,
                shortLabel: qualityLabel.replacingOccurrences(of: " ", with: ""),
                detailText: detailParts.joined(separator: " • "),
                sortHeight: height,
                sortBitrate: bitrate,
                hasAudio: hasAudio,
                fileExtension: container,
                requiresCookies: requiresCookies,
                audioURL: hasAudio ? nil : bestAudio?.url,
                audioFileExtension: hasAudio ? nil : bestAudio?.fileExtension,
                expectedDurationSeconds: format.approxDurationMs.flatMap(Double.init).map { $0 / 1000 } ?? videoLengthSeconds
            )
        }

        var seen = Set<String>()
        return mapped
            .sorted {
                if $0.sortHeight != $1.sortHeight { return $0.sortHeight > $1.sortHeight }
                if $0.hasAudio != $1.hasAudio { return $0.hasAudio && !$1.hasAudio }
                if $0.sortBitrate != $1.sortBitrate { return $0.sortBitrate > $1.sortBitrate }
                return $0.displayName < $1.displayName
            }
            .filter { option in
                let key = "\(option.displayName)|\(option.detailText)"
                if seen.contains(key) {
                    return false
                }
                seen.insert(key)
                return true
            }
    }

    private func buildFormatOptions(from response: SaveTubeAnalyzeResponse) -> [YouTubeFormatOption] {
        response.formats
            .map { format in
                let fileExtension = format.ext.lowercased()
                let sizeText = format.filesize.map(formatByteCount) ?? "Unknown size"
                let detail = [fileExtension.uppercased(), sizeText].joined(separator: " • ")
                return YouTubeFormatOption(
                    id: format.formatID,
                    url: nil,
                    displayName: format.quality,
                    shortLabel: format.quality.replacingOccurrences(of: " ", with: ""),
                    detailText: detail,
                    sortHeight: format.height ?? parseHeight(from: format.quality) ?? 0,
                    sortBitrate: 0,
                    hasAudio: true,
                    fileExtension: fileExtension,
                    requiresCookies: false,
                    audioURL: nil,
                    audioFileExtension: nil,
                    expectedDurationSeconds: response.duration.map(Double.init)
                )
            }
            .sorted { $0.sortHeight > $1.sortHeight }
    }

    private func selectBestAudioFormat(from formats: [YouTubeStreamFormat]) -> YouTubeAudioFormat? {
        let audioFormats = formats.compactMap { format -> YouTubeAudioFormat? in
            guard let mimeType = format.mimeType,
                  mimeType.contains("audio/"),
                  let url = format.url else {
                return nil
            }

            let container = inferContainer(from: mimeType)
            let bitrate = format.bitrate ?? 0
            let isPreferredContainer = container == "mp4" || container == "m4a"

            return YouTubeAudioFormat(
                url: url,
                bitrate: bitrate,
                fileExtension: container == "mp4" ? "m4a" : container,
                isPreferredContainer: isPreferredContainer
            )
        }

        return audioFormats.sorted {
            if $0.isPreferredContainer != $1.isPreferredContainer {
                return $0.isPreferredContainer && !$1.isPreferredContainer
            }
            return $0.bitrate > $1.bitrate
        }.first
    }

    private func inferQualityLabel(from format: YouTubeStreamFormat) -> String? {
        if let quality = format.qualityLabel {
            return quality
        }
        if let height = format.height {
            return "\(height)p"
        }
        return nil
    }

    private func inferContainer(from mimeType: String) -> String {
        let leading = mimeType.split(separator: ";").first.map(String.init) ?? mimeType
        let subtype = leading.split(separator: "/").last.map(String.init)?.lowercased() ?? "mp4"
        if subtype == "mp4" || subtype == "webm" || subtype == "3gpp" {
            return subtype
        }
        return "mp4"
    }

    private func parseHeight(from qualityLabel: String) -> Int? {
        let digits = qualityLabel.prefix { $0.isNumber }
        return Int(digits)
    }

    private func loadCookieConfiguration() -> CookieConfiguration {
        guard let url = Bundle.main.url(forResource: "www.youtube.com_cookies", withExtension: "txt"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else {
            return CookieConfiguration(cookies: [:], headerValue: nil)
        }

        var cookies: [String: String] = [:]

        for line in raw.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") {
                continue
            }

            let fields = trimmed.components(separatedBy: "\t")
            guard fields.count >= 7 else { continue }

            let domain = fields[0].lowercased()
            let name = fields[5]
            let value = fields[6]

            guard domain.contains("youtube.com") || domain.contains("google.com") else {
                continue
            }

            cookies[name] = value
        }

        guard !cookies.isEmpty else {
            return CookieConfiguration(cookies: [:], headerValue: nil)
        }

        let headerValue = cookies
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")

        return CookieConfiguration(cookies: cookies, headerValue: headerValue)
    }

    private func sapisidHashAuthorization(from configuration: CookieConfiguration) -> String? {
        guard let sapisid = configuration.cookies["SAPISID"]
            ?? configuration.cookies["__Secure-3PAPISID"]
            ?? configuration.cookies["__Secure-1PAPISID"] else {
            return nil
        }

        let timestamp = String(Int(Date().timeIntervalSince1970))
        let origin = "https://www.youtube.com"
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hash)"
    }

    private func extractJSONObject(after marker: String, in text: String) -> String? {
        guard let markerRange = text.range(of: marker) else {
            return nil
        }

        guard let start = text[markerRange.upperBound...].firstIndex(of: "{") else {
            return nil
        }

        var index = start
        var depth = 0
        var inString = false
        var isEscaped = false

        while index < text.endIndex {
            let character = text[index]

            if inString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                if character == "\"" {
                    inString = true
                } else if character == "{" {
                    depth += 1
                } else if character == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(text[start...index])
                    }
                }
            }

            index = text.index(after: index)
        }

        return nil
    }

    private func downloadMedia(
        from remoteURL: String,
        filePrefix: String,
        defaultExtension: String,
        useCookies: Bool,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> URL {
        guard let url = URL(string: remoteURL) else {
            throw YouTubeDownloaderError.downloadFailed
        }

        let requestStrategies = buildDownloadRequests(for: url, useCookies: useCookies)
        var lastError: Error?
        var successfulResult: (URL, URLResponse)?

        for request in requestStrategies {
            do {
                onProgress?(0)
                let result = try await downloadWithProgress(request: request, onProgress: onProgress)
                if let httpResponse = result.1 as? HTTPURLResponse,
                   (200..<300).contains(httpResponse.statusCode) {
                    onProgress?(1)
                    successfulResult = result
                    break
                }
                lastError = YouTubeDownloaderError.downloadFailed
            } catch {
                lastError = error
            }
        }

        guard let (tempURL, response) = successfulResult else {
            throw lastError ?? YouTubeDownloaderError.downloadFailed
        }

        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            throw YouTubeDownloaderError.downloadFailed
        }

        let fileExtension = inferFileExtension(from: url, response: response, defaultExtension: defaultExtension)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(filePrefix).\(fileExtension)")

        try? FileManager.default.removeItem(at: outputURL)
        try FileManager.default.moveItem(at: tempURL, to: outputURL)

        let attrs = try FileManager.default.attributesOfItem(atPath: outputURL.path)
        guard let bytes = (attrs[.size] as? NSNumber)?.intValue, bytes > 0 else {
            try? FileManager.default.removeItem(at: outputURL)
            throw YouTubeDownloaderError.downloadFailed
        }

        return outputURL
    }

    private func mergeVideoAndAudio(videoURL: URL, audioURL: URL, outputFilePrefix: String, expectedDurationSeconds: Double? = nil) async throws -> URL {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let composition = AVMutableComposition()
        let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(outputFilePrefix)_merged.mp4")
        try? FileManager.default.removeItem(at: outputURL)

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)

        guard let sourceVideoTrack = videoTracks.first,
              let sourceAudioTrack = audioTracks.first,
              let compositionVideoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let compositionAudioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw YouTubeDownloaderError.mergeFailed
        }

        // Use the track's actual sample-bearing timeRange, not asset.duration.
        // YouTube DASH streams often report a longer period duration than the
        // samples cover, which causes AVFoundation to pad the composition with
        // empty frames (e.g. a 1:17 video becoming a 2:33 clip with a black tail).
        let videoTrackRange = try await sourceVideoTrack.load(.timeRange)
        let audioTrackRange = try await sourceAudioTrack.load(.timeRange)
        let assetVideoDuration = try await videoAsset.load(.duration)
        let assetAudioDuration = try await audioAsset.load(.duration)
        let realVideoDuration = videoTrackRange.duration
        let realAudioDuration = audioTrackRange.duration
        let expectedText = expectedDurationSeconds.map { "\($0)" } ?? "nil"
        print("[ByteRaptor] merge durations — video asset: \(CMTimeGetSeconds(assetVideoDuration))s, video track: \(CMTimeGetSeconds(realVideoDuration))s, audio asset: \(CMTimeGetSeconds(assetAudioDuration))s, audio track: \(CMTimeGetSeconds(realAudioDuration))s, expected: \(expectedText)s")
        var usableDuration = CMTimeMinimum(realVideoDuration, realAudioDuration)
        if let expected = expectedDurationSeconds, expected > 0 {
            let expectedCM = CMTime(seconds: expected, preferredTimescale: 600)
            if CMTimeCompare(expectedCM, usableDuration) < 0 {
                usableDuration = expectedCM
            }
        }
        let videoInsertRange = CMTimeRange(start: videoTrackRange.start, duration: usableDuration)
        let audioInsertRange = CMTimeRange(start: audioTrackRange.start, duration: usableDuration)

        try compositionVideoTrack.insertTimeRange(videoInsertRange, of: sourceVideoTrack, at: .zero)
        try compositionAudioTrack.insertTimeRange(audioInsertRange, of: sourceAudioTrack, at: .zero)
        compositionVideoTrack.preferredTransform = try await sourceVideoTrack.load(.preferredTransform)

        guard let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw YouTubeDownloaderError.mergeFailed
        }

        let exportRange = CMTimeRange(start: .zero, duration: usableDuration)
        exportSession.outputURL = outputURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true
        exportSession.timeRange = exportRange

        do {
            try await exportSession.export(to: outputURL, as: .mp4)
        } catch {
            throw error
        }

        return outputURL
    }

    private func buildDownloadRequests(for url: URL, useCookies: Bool) -> [URLRequest] {
        var requests: [URLRequest] = []

        var plain = URLRequest(url: url)
        plain.timeoutInterval = 180
        requests.append(plain)

        var browser = URLRequest(url: url)
        browser.timeoutInterval = 180
        browser.setValue(browserUserAgent, forHTTPHeaderField: "User-Agent")
        browser.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        browser.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        requests.append(browser)

        if useCookies, let cookieHeader = loadCookieConfiguration().headerValue {
            var authenticated = browser
            authenticated.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            requests.append(authenticated)
        }

        return requests
    }

    private func saveToPhotoLibrary(videoFileURL: URL) async throws {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard auth == .authorized || auth == .limited else {
            throw YouTubeDownloaderError.photoAccessDenied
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
                    continuation.resume(throwing: YouTubeDownloaderError.saveFailed)
                }
            }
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
            if mime.contains("webm") { return "webm" }
            if mime.contains("3gpp") { return "3gp" }
        }

        return defaultExtension
    }

    private func makeSafeFileName(_ value: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        let cleaned = value.components(separatedBy: invalid).joined(separator: "_")
        let collapsed = cleaned.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let trimmed = collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "youtube_video" : trimmed
    }

    private func preferredVideoFilePrefix() -> String {
        return "video_\(seedTimestamp())"
    }

    private func seedTimestamp() -> String {
        String(Int(Date().timeIntervalSince1970))
    }

    private func downloadWithProgress(
        request: URLRequest,
        onProgress: ((Double) -> Void)? = nil
    ) async throws -> (URL, URLResponse) {
        try await BackgroundDownloadManager.shared.download(
            request: request,
            onProgress: onProgress ?? { _ in }
        )
    }

    private func formatByteCount(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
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

    private var browserUserAgent: String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"
    }

    private var saveTubeUserAgent: String {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.3.1 Safari/605.1.15"
    }

    private func presentError(_ message: String) {
        alertMessage = message
        showAlert = true
    }
}

private struct YouTubeFormatOption: Identifiable {
    let id: String
    let url: String?
    let displayName: String
    let shortLabel: String
    let detailText: String
    let sortHeight: Int
    let sortBitrate: Int
    let hasAudio: Bool
    let fileExtension: String
    let requiresCookies: Bool
    let audioURL: String?
    let audioFileExtension: String?
    let expectedDurationSeconds: Double?
}

private struct CookieConfiguration {
    let cookies: [String: String]
    let headerValue: String?
}

private struct YouTubeAudioFormat {
    let url: String
    let bitrate: Int
    let fileExtension: String
    let isPreferredContainer: Bool
}

private struct SaveTubeQuickInfoResponse: Decodable {
    let success: Bool
    let title: String?
    let videoID: String?

    enum CodingKeys: String, CodingKey {
        case success
        case title
        case videoID = "video_id"
    }
}

private struct SaveTubeAnalyzeResponse: Decodable {
    let success: Bool
    let title: String
    let duration: Int?
    let formats: [SaveTubeFormat]
    let message: String?

    struct SaveTubeFormat: Decodable {
        let ext: String
        let filesize: Int64?
        let formatID: String
        let height: Int?
        let method: String?
        let quality: String

        enum CodingKeys: String, CodingKey {
            case ext
            case filesize
            case formatID = "format_id"
            case height
            case method
            case quality
        }
    }
}

private struct SaveTubeDownloadURLResponse: Decodable {
    let success: Bool
    let downloadURL: String?
    let message: String?

    enum CodingKeys: String, CodingKey {
        case success
        case downloadURL = "download_url"
        case message
    }
}

@MainActor
private final class SaveTubeWebClient: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private var loadContinuation: CheckedContinuation<Void, Error>?
    private var isLoaded = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.customUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.3.1 Safari/605.1.15"
        webView.navigationDelegate = self
    }

    func postJSON<T: Decodable>(
        path: String,
        body: [String: String],
        responseType: T.Type
    ) async throws -> T {
        do {
            return try await performPost(path: path, body: body, responseType: responseType, forceReload: false)
        } catch {
            return try await performPost(path: path, body: body, responseType: responseType, forceReload: true)
        }
    }

    private func performPost<T: Decodable>(
        path: String,
        body: [String: String],
        responseType: T.Type,
        forceReload: Bool
    ) async throws -> T {
        try await ensureLoaded(forceReload: forceReload)

        let raw = try await webView.callAsyncJavaScript(
            """
            const controller = new AbortController();
            const timer = setTimeout(() => controller.abort(), 20000);
            try {
                const response = await fetch(`https://savetube.us/${path}`, {
                    method: "POST",
                    headers: { "Content-Type": "application/json", "Accept": "*/*" },
                    credentials: "include",
                    body: JSON.stringify(body),
                    signal: controller.signal
                });
                clearTimeout(timer);
                return JSON.stringify({ status: response.status, body: await response.text() });
            } catch(e) {
                clearTimeout(timer);
                throw e;
            }
            """,
            arguments: [
                "path": path,
                "body": body
            ],
            in: nil,
            contentWorld: .page
        )
        guard let serialized = raw as? String,
              let payloadData = serialized.data(using: .utf8) else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        let payload = try JSONDecoder().decode(SaveTubeJavaScriptResponse.self, from: payloadData)
        guard (200..<300).contains(payload.status),
              let bodyData = payload.body.data(using: .utf8) else {
            throw YouTubeDownloaderError.metadataUnavailable
        }

        return try JSONDecoder().decode(T.self, from: bodyData)
    }

    private func ensureLoaded(forceReload: Bool) async throws {
        if isLoaded && !forceReload { return }

        isLoaded = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loadContinuation = continuation
            let request = URLRequest(url: URL(string: "https://savetube.us/fr/")!)
            webView.load(request)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        loadContinuation?.resume(returning: ())
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadContinuation?.resume(throwing: error)
        loadContinuation = nil
    }
}

private struct SaveTubeJavaScriptResponse: Decodable {
    let status: Int
    let body: String
}


private struct YouTubeLookupResult {
    let response: YouTubePlayerResponse
    let requiresCookies: Bool
}

private struct YouTubeClientProfile {
    let clientName: String
    let headerClientName: String
    let clientVersion: String
    let deviceModel: String
    let osName: String
    let osVersion: String
    let userAgent: String

    static let anonymousAndroidVR = YouTubeClientProfile(
        clientName: "ANDROID_VR",
        headerClientName: "28",
        clientVersion: "1.60.19",
        deviceModel: "Quest 3",
        osName: "Android",
        osVersion: "12",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12; en_US; Quest 3; Build/SQ3A.220605.009.A1) gzip"
    )

    static let authenticatedIOS = YouTubeClientProfile(
        clientName: "IOS",
        headerClientName: "5",
        clientVersion: "20.10.4",
        deviceModel: "iPhone16,2",
        osName: "iPhone",
        osVersion: "18.3.2",
        userAgent: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; en_US)"
    )
}

private struct YouTubePlayerRequest: Encodable {
    let videoId: String
    let context: Context
    let contentCheckOk: Bool
    let racyCheckOk: Bool
    let playbackContext: PlaybackContext

    struct Context: Encodable {
        let client: Client

        struct Client: Encodable {
            let clientName: String
            let clientVersion: String
            let deviceModel: String
            let hl: String
            let osName: String
            let osVersion: String
            let userAgent: String
        }
    }

    struct PlaybackContext: Encodable {
        let contentPlaybackContext: ContentPlaybackContext

        struct ContentPlaybackContext: Encodable {
            let html5Preference: String
        }
    }
}

private struct YouTubePlayerResponse: Decodable {
    let streamingData: YouTubeStreamingData?
    let videoDetails: YouTubeVideoDetails?
    let playabilityStatus: YouTubePlayabilityStatus?
}

private struct YouTubeStreamingData: Decodable {
    let formats: [YouTubeStreamFormat]?
    let adaptiveFormats: [YouTubeStreamFormat]?
}

private struct YouTubeVideoDetails: Decodable {
    let title: String?
    let lengthSeconds: String?
}

private struct YouTubePlayabilityStatus: Decodable {
    let status: String?
    let reason: String?
    let messages: [String]?
}

private struct YouTubeStreamFormat: Decodable {
    let itag: Int?
    let url: String?
    let mimeType: String?
    let bitrate: Int?
    let width: Int?
    let height: Int?
    let fps: Int?
    let qualityLabel: String?
    let audioQuality: String?
    let audioChannels: Int?
    let contentLength: String?
    let approxDurationMs: String?

    var hasAudio: Bool {
        if audioQuality != nil { return true }
        if let audioChannels, audioChannels > 0 { return true }
        guard let mimeType else { return false }
        return mimeType.contains("mp4a") || mimeType.contains("opus") || mimeType.contains("vorbis")
    }
}

private enum YouTubeDownloaderError: LocalizedError {
    case invalidURL
    case metadataUnavailable
    case noFormatsFound
    case playabilityFailure(String)
    case downloadFailed
    case mergeFailed
    case authenticatedFormatsUnavailable
    case serviceFailure(String)
    case photoAccessDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid YouTube video URL."
        case .metadataUnavailable:
            return "Could not load YouTube video metadata."
        case .noFormatsFound:
            return "No downloadable qualities were found for this video."
        case .playabilityFailure(let reason):
            return reason
        case .downloadFailed:
            return "The selected quality could not be downloaded."
        case .mergeFailed:
            return "The video downloaded, but combining it with audio failed."
        case .authenticatedFormatsUnavailable:
            return "YouTube accepted the sign-in cookies, but did not expose downloadable streams for this video."
        case .serviceFailure(let message):
            return message
        case .photoAccessDenied:
            return "Photos permission denied. Enable it in Settings."
        case .saveFailed:
            return "The download completed but saving to Photos failed."
        }
    }
}

#Preview {
    YouTubeDownloaderView()
}
