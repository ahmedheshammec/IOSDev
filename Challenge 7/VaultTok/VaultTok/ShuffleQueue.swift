
//
//  ShuffleQueue.swift
//  VaultTok
//
//  Deck-shuffle engine: plays every video once before reshuffling.
//

import Foundation

class ShuffleQueue {

    private var allIdentifiers: [String] = []
    private(set) var shuffled: [String] = []
    private(set) var index: Int = 0

    var count: Int { shuffled.count }
    var isEmpty: Bool { shuffled.isEmpty }

    var currentIdentifier: String? {
        guard !shuffled.isEmpty else { return nil }
        return shuffled[index]
    }

    var previousIdentifier: String? {
        guard index > 0 else { return nil }
        return shuffled[index - 1]
    }

    var nextIdentifier: String? {
        guard !shuffled.isEmpty else { return nil }
        let next = index + 1
        return next < shuffled.count ? shuffled[next] : nil
    }

    var hasPrevious: Bool { index > 0 }

    func load(identifiers: [String]) {
        allIdentifiers = identifiers
        shuffled = identifiers.shuffled()
        index = 0
    }

    /// Advance to next. Reshuffles entire deck when the last video is reached.
    func moveNext() {
        index += 1
        if index >= shuffled.count {
            shuffled = allIdentifiers.shuffled()
            index = 0
        }
    }

    func movePrevious() {
        guard index > 0 else { return }
        index -= 1
    }
}
