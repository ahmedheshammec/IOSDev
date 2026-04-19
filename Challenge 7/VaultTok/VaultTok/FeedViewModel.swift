
//
//  FeedViewModel.swift
//  VaultTok
//
//  Owns the array of VideoPlayerModel instances and drives play/pause
//  as the user scrolls through the feed.
//
//  Phase 7: wantsAdvance / requestAdvance / nextID for auto-advance.
//  Phase 8: preloadAround / unloadFar for windowed AVPlayer management.
//           Keeps at most (ahead + behind + 1) ≈ 9 AVPlayers in memory.
//

import Foundation
import Observation

@Observable
class FeedViewModel {

    /// The ordered list of player models shown in the feed.
    private(set) var models: [VideoPlayerModel]

    /// Non-nil when a video has ended and FeedView should advance.
    var wantsAdvance: String?

    private let queue: ShuffleQueue
    private let allIdentifiers: [String]

    init(identifiers: [String]) {
        self.allIdentifiers = identifiers
        let q = ShuffleQueue()
        q.load(identifiers: identifiers)
        self.queue  = q
        self.models = q.shuffled.map { VideoPlayerModel(identifier: $0) }
    }

    // MARK: - Playback control

    func play(id: String)  { model(for: id)?.play() }
    func pause(id: String) { model(for: id)?.pause() }

    func model(for id: String) -> VideoPlayerModel? {
        models.first(where: { $0.id == id })
    }

    var firstID: String? { models.first?.id }

    // MARK: - Windowed preload / unload (Phase 8)

    /// Preload models within `ahead` positions after `id`, and `behind` positions before.
    /// Models outside `keepDistance` in either direction are unloaded.
    func manageWindow(around id: String, ahead: Int = 3, behind: Int = 1, keepDistance: Int = 5) {
        guard let centerIndex = models.firstIndex(where: { $0.id == id }) else { return }

        for (index, m) in models.enumerated() {
            let distance = index - centerIndex  // negative = before, positive = after
            if distance >= 0 && distance <= ahead {
                // In preload window ahead — preload if not already loaded
                m.preload()
            } else if distance < 0 && abs(distance) <= behind {
                // Keep behind video loaded (don't unload the one we just came from)
                // but don't actively preload if not started
                break
            }
            if abs(distance) > keepDistance {
                m.unload()
            }
        }
    }

    // MARK: - Auto-advance helpers (Phase 7)

    func requestAdvance(from id: String) {
        wantsAdvance = id
    }

    func nextID(after id: String) -> String? {
        guard let index = models.firstIndex(where: { $0.id == id }) else { return nil }
        let next = index + 1
        return next < models.count ? models[next].id : nil
    }

    // MARK: - Feed mutations

    func reshuffle() {
        // Unload all current players before rebuilding
        models.forEach { $0.unload() }
        queue.load(identifiers: allIdentifiers)
        models = queue.shuffled.map { VideoPlayerModel(identifier: $0) }
    }

    @discardableResult
    func remove(id: String) -> String? {
        guard let index = models.firstIndex(where: { $0.id == id }) else { return nil }
        models.remove(at: index)
        guard !models.isEmpty else { return nil }
        return models[min(index, models.count - 1)].id
    }
}
