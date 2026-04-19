
//
//  PhotoLibraryManager.swift
//  VaultTok
//
//  Phase 8: Identifier cache in UserDefaults.
//  • On launch — if a cache exists, populate videoIdentifiers immediately
//    (zero loading delay) then kick off a background refresh.
//  • After every scan — write the fresh identifier list back to the cache
//    so the next launch is instant again.
//

@preconcurrency import Photos
import SwiftUI
import Observation

private let kCacheKey = "vaulttok.videoIdentifiers.v1"

@Observable
class PhotoLibraryManager {

    static let shared = PhotoLibraryManager()

    var authorizationStatus: PHAuthorizationStatus = .notDetermined
    var videoIdentifiers: [String] = []
    var isLoading = false

    private init() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    // MARK: - Public API

    /// Call on launch — uses cache for instant display, then refreshes in background.
    func checkAndLoad() async {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = status

        guard status == .authorized || status == .limited else { return }

        // 1. Serve cached identifiers immediately (instant feed on re-launch).
        if let cached = loadCache(), !cached.isEmpty {
            videoIdentifiers = cached
            // 2. Background-refresh the library without blocking the UI.
            Task { await scanVideos(updateLoadingIndicator: false) }
        } else {
            // First launch or empty cache — show spinner and scan normally.
            await scanVideos(updateLoadingIndicator: true)
        }
    }

    /// Request permission then scan.
    func requestPermission() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        if status == .authorized || status == .limited {
            await scanVideos(updateLoadingIndicator: true)
        }
    }

    /// Fetch ALL video assets from the Photos library, sorted newest-first.
    func scanVideos(updateLoadingIndicator: Bool = true) async {
        if updateLoadingIndicator { isLoading = true }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let result = PHAsset.fetchAssets(with: .video, options: fetchOptions)

        var identifiers: [String] = []
        result.enumerateObjects { asset, _, _ in
            identifiers.append(asset.localIdentifier)
        }

        videoIdentifiers = identifiers
        if updateLoadingIndicator { isLoading = false }

        // Persist for next launch.
        saveCache(identifiers)
    }

    // MARK: - Cache helpers

    private func loadCache() -> [String]? {
        guard let data = UserDefaults.standard.data(forKey: kCacheKey),
              let ids  = try? JSONDecoder().decode([String].self, from: data)
        else { return nil }
        return ids
    }

    private func saveCache(_ identifiers: [String]) {
        guard let data = try? JSONEncoder().encode(identifiers) else { return }
        UserDefaults.standard.set(data, forKey: kCacheKey)
    }
}
