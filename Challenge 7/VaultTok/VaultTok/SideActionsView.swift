
//
//  SideActionsView.swift
//  VaultTok
//
//  Right-side action buttons overlaid on the feed (TikTok-style).
//  Icons are 50 % of the original size (15 pt) and label text has been
//  removed from the UI. Accessibility labels are preserved via
//  .accessibilityLabel(_:).
//

import SwiftUI

struct SideActionsView: View {

    var model: VideoPlayerModel
    var onDelete: () -> Void

    @State private var showTagSheet      = false
    @State private var showShare         = false
    @State private var shareURL: URL?
    @State private var showDeleteConfirm = false
    @State private var isFetchingShare   = false

    var body: some View {
        VStack(spacing: 18) {

            // ❤️ Favorite
            SideButton(
                icon: model.isFavorite ? "heart.fill" : "heart",
                color: model.isFavorite ? .red : .white,
                label: model.isFavorite ? "Unfavorite" : "Favorite"
            ) {
                Task { await model.toggleFavorite() }
            }

            // 🏷 Tag
            SideButton(icon: "tag.fill", color: .white, label: "Tag") {
                showTagSheet = true
            }

            // ↑ Share
            SideButton(
                icon: isFetchingShare ? "ellipsis.circle" : "square.and.arrow.up",
                color: .white,
                label: "Share"
            ) {
                guard !isFetchingShare else { return }
                isFetchingShare = true
                Task {
                    shareURL = await model.videoURL()
                    isFetchingShare = false
                    if shareURL != nil { showShare = true }
                }
            }

            // 🗑 Delete
            SideButton(icon: "trash.fill", color: .white, label: "Delete") {
                showDeleteConfirm = true
            }
        }
        // MARK: - Sheets & Dialogs
        .sheet(isPresented: $showTagSheet) {
            TagSheetView(assetID: model.id)
        }
        .sheet(isPresented: $showShare) {
            if let url = shareURL {
                ShareSheet(items: [url])
            }
        }
        .confirmationDialog(
            "Move to Recently Deleted?",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Video", role: .destructive) {
                Task {
                    await model.deleteFromLibrary()
                    onDelete()
                }
            }
        } message: {
            Text("This video will be moved to Recently Deleted in Photos.")
        }
    }
}

// MARK: - SideButton
//
// Icon-only at 50 % of the original 30 pt size (= 15 pt).
// The label is used solely for VoiceOver — it is not rendered on screen.

struct SideButton: View {

    let icon: String
    let color: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
                .frame(width: 44, height: 44)   // generous tap target
        }
        .accessibilityLabel(label)
    }
}
