
//
//  MetadataStore.swift
//  VaultTok
//
//  Phase 4 — local metadata (tags, ratings, notes, collections).
//  Stored as JSON in UserDefaults. No CoreData needed; the dataset is small.
//

import Foundation
import Observation

// MARK: - Model

struct VideoMeta: Codable, Equatable {
    var assetIdentifier: String
    var rating: Int = 0          // 0 = unrated, 1–5 stars
    var note: String = ""
    var tags: [String] = []
    var collections: [String] = []
}

// MARK: - Store

@Observable
class MetadataStore {

    static let shared = MetadataStore()

    private var store: [String: VideoMeta] = [:]
    private(set) var allCollections: [String] = []
    private(set) var allTags: [String] = []

    private let storeKey       = "vaulttok.metadata.v1"
    private let collectionsKey = "vaulttok.collections.v1"

    private init() { load() }

    // MARK: - Read

    func meta(for id: String) -> VideoMeta {
        store[id] ?? VideoMeta(assetIdentifier: id)
    }

    func videosWithTag(_ tag: String) -> [String] {
        store.values.filter { $0.tags.contains(tag) }.map { $0.assetIdentifier }
    }

    func videosInCollection(_ collection: String) -> [String] {
        store.values.filter { $0.collections.contains(collection) }.map { $0.assetIdentifier }
    }

    // MARK: - Write

    func save(_ meta: VideoMeta) {
        store[meta.assetIdentifier] = meta
        refreshDerived()
        persist()
    }

    func addTag(_ tag: String, to id: String) {
        let t = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty else { return }
        var m = meta(for: id)
        guard !m.tags.contains(t) else { return }
        m.tags.append(t)
        save(m)
    }

    func removeTag(_ tag: String, from id: String) {
        var m = meta(for: id)
        m.tags.removeAll { $0 == tag }
        save(m)
    }

    func setRating(_ rating: Int, for id: String) {
        var m = meta(for: id)
        m.rating = rating
        save(m)
    }

    func setNote(_ note: String, for id: String) {
        var m = meta(for: id)
        m.note = note
        save(m)
    }

    func addToCollection(_ collection: String, id: String) {
        let c = collection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty else { return }
        var m = meta(for: id)
        guard !m.collections.contains(c) else { return }
        m.collections.append(c)
        save(m)
    }

    func removeFromCollection(_ collection: String, id: String) {
        var m = meta(for: id)
        m.collections.removeAll { $0 == collection }
        save(m)
    }

    func createCollection(_ name: String) {
        let c = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !c.isEmpty, !allCollections.contains(c) else { return }
        allCollections.append(c)
        persistCollections()
    }

    func deleteCollection(_ name: String) {
        allCollections.removeAll { $0 == name }
        // Remove collection reference from all videos
        for key in store.keys {
            store[key]?.collections.removeAll { $0 == name }
        }
        persistCollections()
        persist()
    }

    // MARK: - Persistence

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storeKey),
           let decoded = try? JSONDecoder().decode([String: VideoMeta].self, from: data) {
            store = decoded
        }
        if let data = UserDefaults.standard.data(forKey: collectionsKey),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            allCollections = decoded
        }
        refreshDerived()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(data, forKey: storeKey)
        }
    }

    private func persistCollections() {
        if let data = try? JSONEncoder().encode(allCollections) {
            UserDefaults.standard.set(data, forKey: collectionsKey)
        }
    }

    private func refreshDerived() {
        allTags = Set(store.values.flatMap { $0.tags }).sorted()
    }
}
