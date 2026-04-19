
//
//  VideoCell.swift
//  VaultTok
//
//  Full-screen video cell. Progress bar and action overlays live in FeedView.
//
//  Phase 8: loadFailed state shows an error card instead of spinning forever.
//

import SwiftUI

struct VideoCell: View {

    var model: VideoPlayerModel

    var body: some View {
        ZStack {
            Color.black

            if model.loadFailed {
                // Asset unavailable (not downloaded from iCloud, corrupted, etc.)
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(.white.opacity(0.6))
                    Text("Video unavailable")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.5))
                }
            } else if let player = model.player {
                AVPlayerLayerView(player: player)
                    .ignoresSafeArea()
            } else {
                // Loading — show spinner only while a request is in flight
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.5)
            }
        }
        .background(Color.black)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !model.loadFailed else { return }
            model.togglePlayPause()
        }
    }
}

// MARK: - ProgressBar (seek-capable)
//
// The visual bar is 3 pt tall; the tap / drag target is 20 pt so the bar
// is easy to scrub with a finger. Pass onSeek to enable scrubbing; omit
// for display-only use (e.g. previews).
//
// Drag or tap anywhere on the bar: the normalised position (0…1) is
// forwarded to onSeek, which calls VideoPlayerModel.seek(to:).

struct ProgressBar: View {

    let progress: Double                    // 0 … 1
    var onSeek: ((Double) -> Void)? = nil   // nil = display only

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // Background track
                Rectangle()
                    .fill(Color.white.opacity(0.25))
                    .frame(maxWidth: .infinity)
                    .frame(height: 3)

                // Filled portion — no animation so scrubbing feels instant
                Rectangle()
                    .fill(Color.white)
                    .frame(width: max(0, geo.size.width * CGFloat(progress)), height: 3)
                    .animation(.none, value: progress)
            }
            // Expand to fill the full 20 pt touch zone
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let p = max(0.0, min(1.0,
                            Double(value.location.x / geo.size.width)))
                        onSeek?(p)
                    }
            )
        }
        // 20 pt hit area; the 3 pt visual bar is vertically centred inside it
        .frame(height: 20)
    }
}
