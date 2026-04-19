
//
//  VideoPlayerModel.swift
//  VaultTok
//
//  Wraps AVPlayer for a single PHAsset video.
//  Lives entirely on the MainActor (implicit via project build setting).
//
//  Performance architecture (Phase 8):
//  • AVPlayer is created lazily — NOT in init.
//  • preload() starts the PHImageManager request.
//  • unload() discards the AVPlayer and resets state.
//  • A loadGeneration counter ensures stale PHImageManager callbacks
//    (from an unload() that raced with an in-flight request) are silently dropped.
//

@preconcurrency import Photos
@preconcurrency import AVFoundation
import CoreMedia
import Observation

@Observable
class VideoPlayerModel: Identifiable {

    let id: String   // PHAsset.localIdentifier

    var player: AVPlayer?
    var isLoading    = false   // true only while an active request is in flight
    var isPlaying    = false
    var isFavorite   = false
    var loadFailed   = false   // true when PHImageManager returns nil playerItem
    var duration: Double = 0
    var currentTime: Double = 0

    // Set before the player is ready; preload() + play() auto-plays on load.
    private var pendingPlay = false

    // Phase 7 — set by FeedView to handle auto-advance.
    var onVideoEnd: (() -> Void)?

    // Generation counter — incremented every preload/unload so stale callbacks are dropped.
    private var loadGeneration = 0
    private var hasStartedLoading = false

    private var loopObserver: NSObjectProtocol?
    private var timeObserver: Any?

    init(identifier: String) {
        self.id = identifier
        // No eager loading — call preload() explicitly.
    }

    deinit {
        cleanupObservers()
    }

    // MARK: - Lazy loading

    /// Begin loading the AVPlayer for this video (idempotent — safe to call multiple times).
    func preload() {
        guard !hasStartedLoading, player == nil, !loadFailed else { return }
        hasStartedLoading = true
        loadGeneration += 1
        let gen = loadGeneration
        isLoading = true
        Task { await loadVideo(generation: gen) }
    }

    /// Release the AVPlayer and reset all playback state.
    func unload() {
        loadGeneration += 1   // invalidate any in-flight request
        hasStartedLoading = false
        cleanupObservers()
        player?.pause()
        player = nil
        isLoading  = false
        isPlaying  = false
        loadFailed = false
        pendingPlay = false
        currentTime = 0
        onVideoEnd = nil
    }

    // MARK: - Playback

    func play() {
        pendingPlay = true
        if player == nil {
            preload()          // will auto-play once loaded (pendingPlay flag)
            return
        }
        player?.play()
        isPlaying = true
    }

    func pause() {
        pendingPlay = false
        player?.pause()
        isPlaying = false
    }

    func togglePlayPause() {
        isPlaying ? pause() : play()
    }

    var progress: Double {
        guard duration > 0 else { return 0 }
        return min(currentTime / duration, 1.0)
    }

    // MARK: - Seeking

    func seek(to progress: Double) {
        guard let player, duration > 0 else { return }
        let seconds = max(0, min(duration, progress * duration))
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = seconds
    }

    // MARK: - Photos Actions

    func toggleFavorite() async {
        let results = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = results.firstObject else { return }
        let newValue = !asset.isFavorite
        try? await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest(for: asset).isFavorite = newValue
        }
        isFavorite = newValue
    }

    func deleteFromLibrary() async {
        let results = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = results.firstObject else { return }
        try? await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets([asset] as NSFastEnumeration)
        }
    }

    func videoURL() async -> URL? {
        let results = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = results.firstObject else { return nil }
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: nil) { avAsset, _, _ in
                continuation.resume(returning: (avAsset as? AVURLAsset)?.url)
            }
        }
    }

    // MARK: - Private loading

    private func loadVideo(generation: Int) async {
        let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
        guard let asset = fetchResult.firstObject else {
            if loadGeneration == generation {
                isLoading  = false
                loadFailed = true
            }
            return
        }

        duration = asset.duration

        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true   // allow iCloud downloads
        options.deliveryMode = .automatic

        var didComplete = false

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { [weak self] playerItem, _ in
                guard let self else {
                    if !didComplete { didComplete = true; continuation.resume() }
                    return
                }

                // Ignore stale callbacks from a previous generation.
                guard self.loadGeneration == generation else {
                    if !didComplete { didComplete = true; continuation.resume() }
                    return
                }

                guard !didComplete else { return }
                didComplete = true

                guard let playerItem else {
                    // nil playerItem → asset unavailable (iCloud not downloaded, corrupted, etc.)
                    Task { @MainActor [weak self] in
                        guard let self, self.loadGeneration == generation else {
                            continuation.resume()
                            return
                        }
                        self.isLoading  = false
                        self.loadFailed = true
                        continuation.resume()
                    }
                    return
                }

                Task { @MainActor [weak self] in
                    guard let self, self.loadGeneration == generation, self.player == nil else {
                        continuation.resume()
                        return
                    }
                    let player = AVPlayer(playerItem: playerItem)
                    self.player    = player
                    self.isLoading = false
                    self.isFavorite = asset.isFavorite
                    if self.pendingPlay {
                        player.play()
                        self.isPlaying = true
                    }
                    self.setupLoop(for: player)
                    self.setupTimeObserver(for: player)
                    continuation.resume()
                }
            }
        }
    }

    // MARK: - Loop / end-of-video

    private func setupLoop(for player: AVPlayer) {
        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: player.currentItem,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let autoAdvance = UserDefaults.standard.bool(forKey: "vaulttok.autoadvance")
            if autoAdvance, let callback = self.onVideoEnd {
                callback()
            } else {
                player.seek(to: .zero)
                player.play()
            }
        }
    }

    private func setupTimeObserver(for player: AVPlayer) {
        let interval = CMTime(seconds: 0.1, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            self?.currentTime = time.seconds
        }
    }

    private func cleanupObservers() {
        if let obs = loopObserver { NotificationCenter.default.removeObserver(obs) }
        loopObserver = nil
        if let obs = timeObserver { player?.removeTimeObserver(obs) }
        timeObserver = nil
    }
}
