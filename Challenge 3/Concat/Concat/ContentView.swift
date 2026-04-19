@preconcurrency import AVFoundation
import AVKit
import Combine
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Models

enum EditingMode: String, CaseIterable {
    case video = "Video"
    case audio = "Audio"
}

struct AudioRegion: Identifiable, Equatable {
    let id = UUID()
    var startTime: Double
    var endTime: Double
    var volume: Float = 1.0
    var fadeInDuration: Double = 0.0
    var fadeOutDuration: Double = 0.0

    var duration: Double { endTime - startTime }
}

struct TimelineClip: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let duration: Double
    let displayName: String
    var marks: [Double] = []
    /// Active region handles visible in the UI — cleared by "Clear All".
    var audioRegions: [AudioRegion] = []
    /// Permanently committed effects — updated when regions are created/edited,
    /// preserved when handles are cleared, and used by the waveform display & export.
    var committedAudioRegions: [AudioRegion] = []
}

// MARK: - ContentView

struct ContentView: View {
    @StateObject private var viewModel = ConcatEditorViewModel()
    @State private var selectedVideoItem: PhotosPickerItem?
    @State private var isPlayerFullscreen = false
    @State private var showImportOptions = false
    @State private var isPhotoPickerPresented = false
    @State private var isFileImporterPresented = false
    @State private var draggedClip: TimelineClip?
    @State private var showCloseConfirmation = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let player = viewModel.player {
                        ZStack(alignment: .bottomTrailing) {
                            VideoPlayer(player: player)
                                .frame(height: 250)
                                .clipShape(RoundedRectangle(cornerRadius: 16))

                            Button(action: { isPlayerFullscreen = true }) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right.circle.fill")
                                    .font(.title3)
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(.white)
                                    .padding(8)
                                    .background(.black.opacity(0.45), in: Circle())
                            }
                            .padding(10)
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(.gray.opacity(0.12))
                            .frame(height: 250)
                            .overlay {
                                Text("Add footage from timeline +")
                                    .foregroundStyle(.secondary)
                            }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Current")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(viewModel.currentTimeLabel)
                                .monospacedDigit()
                                .font(.headline)
                        }

                        // Mode toggle
                        Picker("Mode", selection: $viewModel.editingMode) {
                            ForEach(EditingMode.allCases, id: \.self) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: viewModel.editingMode) { _, newMode in
                            if newMode == .audio {
                                viewModel.loadWaveformForSelectedClip()
                            }
                        }

                        // Timeline view
                        if viewModel.editingMode == .video {
                            scrubTimeline
                        } else {
                            waveformTimeline
                        }

                        // Playback controls
                        HStack(spacing: 12) {
                            Button(action: { viewModel.goToPreviousMarker() }) {
                                Image(systemName: "chevron.left.to.line")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.editingMode == .video
                                ? viewModel.selectedMarks.isEmpty
                                : viewModel.selectedAudioRegions.isEmpty)

                            Button(action: { viewModel.togglePlayback() }) {
                                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title3.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(viewModel.isPlaying ? .orange : .green)
                            .disabled(viewModel.player == nil)

                            Button(action: { viewModel.goToNextMarker() }) {
                                Image(systemName: "chevron.right.to.line")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(viewModel.editingMode == .video
                                ? viewModel.selectedMarks.isEmpty
                                : viewModel.selectedAudioRegions.isEmpty)
                        }

                        // Mark row
                        HStack(spacing: 12) {
                            Button(action: { viewModel.stepFrame(by: -1) }) {
                                Image(systemName: "backward.frame")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            if viewModel.editingMode == .video {
                                Button(action: { viewModel.markCurrentTime() }) {
                                    Label("Mark", systemImage: "bookmark.fill")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            } else {
                                Button(action: { viewModel.markAudioPoint() }) {
                                    Label(
                                        viewModel.pendingAudioStart == nil ? "Mark In" : "Mark Out",
                                        systemImage: viewModel.pendingAudioStart == nil
                                            ? "waveform.badge.plus"
                                            : "waveform.badge.minus"
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(viewModel.pendingAudioStart == nil ? .purple : .orange)
                            }

                            Button(action: { viewModel.stepFrame(by: 1) }) {
                                Image(systemName: "forward.frame")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(width: 30, height: 30)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }

                        // Clear / undo row
                        if viewModel.editingMode == .video {
                            HStack(spacing: 10) {
                                Button("Clear") { viewModel.clearMarks() }
                                    .buttonStyle(.bordered)
                                Button("Clear Marker") { viewModel.clearCurrentMarker() }
                                    .buttonStyle(.borderedProminent)
                                    .disabled(!viewModel.canClearCurrentMarker)
                                Spacer()
                                Button("Undo Last") { viewModel.removeLastMark() }
                                    .buttonStyle(.bordered)
                            }
                            Button(action: { viewModel.subClipAtPlayhead() }) {
                                Label("Sub-Clip", systemImage: "scissors.badge.ellipsis")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.indigo)
                            .disabled(!viewModel.canSubClip)
                        } else {
                            HStack(spacing: 10) {
                                Button("Clear All") { viewModel.clearAudioRegions() }
                                    .buttonStyle(.bordered)
                                    .disabled(viewModel.selectedAudioRegions.isEmpty)
                                Button("Remove Region") { viewModel.removeSelectedAudioRegion() }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.purple)
                                    .disabled(viewModel.selectedAudioRegionID == nil)
                                if viewModel.pendingAudioStart != nil {
                                    Button("Cancel") { viewModel.cancelPendingAudioMark() }
                                        .buttonStyle(.bordered)
                                        .tint(.orange)
                                }
                                Spacer()
                                Button("Undo Last") { viewModel.removeLastAudioRegion() }
                                    .buttonStyle(.bordered)
                                    .disabled(viewModel.selectedAudioRegions.isEmpty)
                            }
                        }

                        // Audio region editor (audio mode only)
                        if viewModel.editingMode == .audio {
                            audioRegionEditor
                        }

                        timelineStrip

                        Button(action: { Task { await viewModel.concatAllClips() } }) {
                            if viewModel.isExporting {
                                ProgressView()
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            } else {
                                Label("Concat Timeline", systemImage: "square.stack.3d.forward.dottedline")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 52)
                            }
                        }
                        .padding(.top, 6)
                        .disabled(!viewModel.canConcat || viewModel.isExporting)
                        .buttonStyle(.borderedProminent)
                    }

                    if let message = viewModel.statusMessage {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if viewModel.editingMode == .video {
                        marksPanel
                    } else {
                        audioRegionsPanel
                    }
                }
                .padding()
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Concat")
                        .font(.headline)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        showCloseConfirmation = true
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .disabled(viewModel.clips.isEmpty)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: selectedVideoItem) { _, newValue in
            guard let newValue else { return }
            Task {
                await viewModel.addVideo(from: newValue)
                // Reset to nil so picking the same video again still fires onChange.
                selectedVideoItem = nil
            }
        }
        .confirmationDialog("Add Footage", isPresented: $showImportOptions, titleVisibility: .visible) {
            Button("Add from Photos") { isPhotoPickerPresented = true }
            Button("Add from Files") { isFileImporterPresented = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(
            isPresented: $isPhotoPickerPresented,
            selection: $selectedVideoItem,
            matching: .videos,
            photoLibrary: .shared()
        )
        .fileImporter(
            isPresented: $isFileImporterPresented,
            allowedContentTypes: [.movie, .video],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task { await viewModel.addVideo(fromFileURL: url) }
            case .failure(let error):
                viewModel.statusMessage = "Import failed: \(error.localizedDescription)"
            }
        }
        .fullScreenCover(isPresented: $isPlayerFullscreen) {
            if let player = viewModel.player {
                FullScreenPlayerView(player: player, isPresented: $isPlayerFullscreen)
            }
        }
        .confirmationDialog(
            "Close Project?",
            isPresented: $showCloseConfirmation,
            titleVisibility: .visible
        ) {
            Button("Close Project", role: .destructive) { viewModel.closeProject() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("All clips and marks will be removed.")
        }
        .alert(
            "Saved Successfully",
            isPresented: Binding(
                get: { viewModel.successMessage != nil },
                set: { isPresented in
                    if !isPresented { viewModel.successMessage = nil }
                }
            )
        ) {
            Button("OK", role: .cancel) { viewModel.successMessage = nil }
        } message: {
            Text(viewModel.successMessage ?? "")
        }
    }

    // MARK: - Scrub Timeline (Video mode)

    private var scrubTimeline: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(.gray.opacity(0.15))

                RoundedRectangle(cornerRadius: 10)
                    .fill(.blue.opacity(0.25))
                    .frame(width: geometry.size.width * viewModel.playheadProgress)

                ForEach(Array(viewModel.selectedMarks.enumerated()), id: \.offset) { index, mark in
                    let xPos = viewModel.duration > 0
                        ? geometry.size.width * (mark / viewModel.duration)
                        : 0
                    Rectangle()
                        .fill(index.isMultiple(of: 2) ? Color.green : Color.orange)
                        .frame(width: 2, height: 36)
                        .offset(x: max(0, min(geometry.size.width - 2, xPos)))
                }

                Rectangle()
                    .fill(.blue)
                    .frame(width: 3, height: 52)
                    .offset(x: max(0, min(geometry.size.width - 3, geometry.size.width * viewModel.playheadProgress)))
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        viewModel.scrub(with: value, timelineWidth: geometry.size.width)
                    }
                    .onEnded { _ in
                        viewModel.endScrub()
                    }
            )
        }
        .frame(height: 52)
    }

    // MARK: - Waveform Timeline (Audio mode)

    private var waveformTimeline: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(white: 0.1))

                // Waveform bars
                if !viewModel.waveformSamples.isEmpty {
                    WaveformView(
                        samples: viewModel.waveformSamples,
                        duration: viewModel.duration,
                        regions: viewModel.waveformDisplayRegions
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                } else if viewModel.isLoadingWaveform {
                    HStack { Spacer(); ProgressView().tint(.white); Spacer() }
                } else if viewModel.selectedClipID != nil {
                    HStack {
                        Spacer()
                        Text("No audio track")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }

                // Audio region overlays
                ForEach(viewModel.selectedAudioRegions) { region in
                    if viewModel.duration > 0 {
                        let startX = geometry.size.width * CGFloat(region.startTime / viewModel.duration)
                        let endX = geometry.size.width * CGFloat(region.endTime / viewModel.duration)
                        Rectangle()
                            .fill(
                                viewModel.selectedAudioRegionID == region.id
                                    ? Color.purple.opacity(0.5)
                                    : Color.blue.opacity(0.3)
                            )
                            .frame(width: max(2, endX - startX), height: geometry.size.height)
                            .offset(x: startX)
                    }
                }

                // Pending Mark In indicator
                if let pendingStart = viewModel.pendingAudioStart, viewModel.duration > 0 {
                    let xPos = geometry.size.width * CGFloat(pendingStart / viewModel.duration)
                    Rectangle()
                        .fill(Color.orange)
                        .frame(width: 2, height: geometry.size.height)
                        .offset(x: max(0, min(geometry.size.width - 2, xPos)))
                }

                // Playhead
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: geometry.size.height)
                    .offset(x: max(0, min(geometry.size.width - 2, geometry.size.width * CGFloat(viewModel.playheadProgress))))
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        viewModel.scrub(with: value, timelineWidth: geometry.size.width)
                    }
                    .onEnded { _ in
                        viewModel.endScrub()
                    }
            )
        }
        .frame(height: 80)
    }

    // MARK: - Audio Region Editor

    @ViewBuilder
    private var audioRegionEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let regionID = viewModel.selectedAudioRegionID,
               let region = viewModel.selectedAudioRegions.first(where: { $0.id == regionID }) {

                HStack {
                    Text("Region: \(viewModel.formatTime(region.startTime)) → \(viewModel.formatTime(region.endTime))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(action: { viewModel.selectedAudioRegionID = nil }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                // Volume
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Image(systemName: "speaker.wave.2")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("Volume")
                            .font(.caption)
                        Spacer()
                        Text(String(format: "%.0f%%", region.volume * 100))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.purple)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(region.volume) },
                            set: { newVal in
                                var updated = region
                                updated.volume = Float(newVal)
                                viewModel.updateAudioRegion(updated)
                            }
                        ),
                        in: 0.0...2.0
                    )
                    .tint(.purple)
                }

                // Fade In
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { region.fadeInDuration > 0 },
                        set: { enabled in
                            var updated = region
                            updated.fadeInDuration = enabled ? min(0.5, region.duration * 0.25) : 0
                            viewModel.updateAudioRegion(updated)
                        }
                    )) {
                        Label("Fade In", systemImage: "arrow.up.right")
                            .font(.caption)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    if region.fadeInDuration > 0 {
                        HStack {
                            Text("Duration")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { region.fadeInDuration },
                                    set: { newVal in
                                        var updated = region
                                        updated.fadeInDuration = newVal
                                        viewModel.updateAudioRegion(updated)
                                    }
                                ),
                                in: 0.01...max(0.01, region.duration * 0.9)
                            )
                            .tint(.green)
                            Text(String(format: "%.2fs", region.fadeInDuration))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }

                // Fade Out
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding(
                        get: { region.fadeOutDuration > 0 },
                        set: { enabled in
                            var updated = region
                            updated.fadeOutDuration = enabled ? min(0.5, region.duration * 0.25) : 0
                            viewModel.updateAudioRegion(updated)
                        }
                    )) {
                        Label("Fade Out", systemImage: "arrow.down.right")
                            .font(.caption)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)

                    if region.fadeOutDuration > 0 {
                        HStack {
                            Text("Duration")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { region.fadeOutDuration },
                                    set: { newVal in
                                        var updated = region
                                        updated.fadeOutDuration = newVal
                                        viewModel.updateAudioRegion(updated)
                                    }
                                ),
                                in: 0.01...max(0.01, region.duration * 0.9)
                            )
                            .tint(.red)
                            Text(String(format: "%.2fs", region.fadeOutDuration))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                    }
                }

            } else if viewModel.selectedClipID != nil {
                Label(
                    viewModel.pendingAudioStart != nil
                        ? "Mark In set at \(viewModel.formatTime(viewModel.pendingAudioStart!)). Now tap Mark Out."
                        : "Tap Mark In to start an audio region.",
                    systemImage: viewModel.pendingAudioStart != nil ? "waveform.badge.exclamationmark" : "waveform"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.purple.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .animation(.easeInOut(duration: 0.2), value: viewModel.selectedAudioRegionID)
    }

    // MARK: - Timeline Strip

    private var timelineStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Timeline (Drag to reorder)")
                .font(.headline)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.clips) { clip in
                        clipCell(clip)
                            .onTapGesture { viewModel.selectClip(clip.id) }
                            .onDrag {
                                draggedClip = clip
                                return NSItemProvider(object: clip.id.uuidString as NSString)
                            }
                            .overlay(alignment: .topTrailing) {
                                Button(action: { viewModel.removeClip(clip.id) }) {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .symbolRenderingMode(.hierarchical)
                                        .foregroundStyle(.secondary)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)
                            }
                            .onDrop(
                                of: [UTType.text],
                                delegate: TimelineClipDropDelegate(
                                    targetClip: clip,
                                    clips: $viewModel.clips,
                                    draggedClip: $draggedClip
                                )
                            )
                    }

                    Button(action: { showImportOptions = true }) {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.title2.weight(.semibold))
                            Text("Add")
                                .font(.caption.weight(.medium))
                        }
                        .foregroundStyle(.blue)
                        .frame(width: 88, height: 70)
                        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(.blue.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [5]))
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func clipCell(_ clip: TimelineClip) -> some View {
        let isSelected = clip.id == viewModel.selectedClipID

        return VStack(alignment: .leading, spacing: 6) {
            Text(clip.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text(viewModel.formatTime(clip.duration))
                .font(.caption2)
                .foregroundStyle(.secondary)
            if !clip.audioRegions.isEmpty {
                Label("\(clip.audioRegions.count)", systemImage: "waveform")
                    .font(.caption2)
                    .foregroundStyle(.purple)
            }
        }
        .padding(10)
        .frame(width: 148, height: 70, alignment: .leading)
        .background(
            isSelected ? .blue.opacity(0.16) : .gray.opacity(0.1),
            in: RoundedRectangle(cornerRadius: 12)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(isSelected ? .blue : .clear, lineWidth: 1.5)
        }
    }

    // MARK: - Marks Panel (Video mode)

    private var marksPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Marks (\(viewModel.selectedMarks.count))")
                .font(.headline)

            if viewModel.selectedClipID == nil {
                Text("Select or add a clip to start marking.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else if viewModel.selectedMarks.isEmpty {
                Text("No marks yet. Add marks in pairs: start/end, start/end...")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else {
                ForEach(Array(viewModel.selectedMarks.enumerated()), id: \.offset) { index, mark in
                    HStack {
                        Text(index.isMultiple(of: 2) ? "Start \(index / 2 + 1)" : "End \(index / 2 + 1)")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(viewModel.formatTime(mark))
                            .monospacedDigit()
                    }
                    .font(.footnote)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Audio Regions Panel (Audio mode)

    private var audioRegionsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Audio Regions (\(viewModel.selectedAudioRegions.count))")
                .font(.headline)

            if viewModel.selectedClipID == nil {
                Text("Select or add a clip to start marking.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else if viewModel.selectedAudioRegions.isEmpty {
                Text("No audio regions yet. Use Mark In → Mark Out to create a region.")
                    .foregroundStyle(.secondary)
                    .font(.footnote)
            } else {
                ForEach(Array(viewModel.selectedAudioRegions.enumerated()), id: \.element.id) { index, region in
                    Button(action: { viewModel.selectedAudioRegionID = region.id }) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Region \(index + 1)")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("\(viewModel.formatTime(region.startTime)) → \(viewModel.formatTime(region.endTime))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(String(format: "%.0f%%", region.volume * 100))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.purple)
                                HStack(spacing: 4) {
                                    if region.fadeInDuration > 0 {
                                        Image(systemName: "arrow.up.right")
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                    if region.fadeOutDuration > 0 {
                                        Image(systemName: "arrow.down.right")
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .background(
                            viewModel.selectedAudioRegionID == region.id
                                ? Color.purple.opacity(0.12)
                                : Color.clear,
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

// MARK: - Waveform View

private struct WaveformView: View {
    let samples: [Float]
    let duration: Double          // clip duration — maps bar index → time
    let regions: [AudioRegion]   // audio regions with volume/fade info

    var body: some View {
        Canvas { context, size in
            guard !samples.isEmpty, duration > 0 else { return }
            let barWidth = size.width / CGFloat(samples.count)
            let midY = size.height / 2

            for (i, sample) in samples.enumerated() {
                let x = CGFloat(i) * barWidth
                let barTime = Double(i) / Double(samples.count) * duration
                let (effectiveVolume, inRegion) = volumeAt(time: barTime)

                let amplitude = CGFloat(sample) * midY * 0.88 * CGFloat(effectiveVolume)
                let rect = CGRect(
                    x: x,
                    y: midY - amplitude,
                    width: max(1, barWidth - 0.5),
                    height: max(2, amplitude * 2)   // min 2px so silent regions show a hairline
                )
                let color: Color = inRegion ? .purple.opacity(0.85) : .blue.opacity(0.75)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.5), with: .color(color))
            }
        }
    }

    /// Returns (effectiveVolume, isInsideRegion) at a given clip time.
    /// Applies linear fade-in / fade-out envelope within each region.
    private func volumeAt(time: Double) -> (Float, Bool) {
        // Iterate all regions and keep the LAST match — mirrors AVFoundation's rule
        // that the most-recently-added ramp wins when regions overlap.
        var best: AudioRegion? = nil
        for region in regions where time >= region.startTime && time <= region.endTime {
            best = region
        }
        guard let region = best else { return (1.0, false) }

        let v       = region.volume
        let fadeIn  = min(region.fadeInDuration,  region.duration * 0.45)
        let fadeOut = min(region.fadeOutDuration, region.duration * 0.45)
        let timeIn  = time - region.startTime
        let timeOut = region.endTime - time

        let effective: Float
        if fadeIn > 0 && timeIn < fadeIn {
            effective = v * Float(timeIn / fadeIn)
        } else if fadeOut > 0 && timeOut < fadeOut {
            effective = v * Float(timeOut / fadeOut)
        } else {
            effective = v
        }
        return (effective, true)
    }
}

// MARK: - Drop Delegate

private struct TimelineClipDropDelegate: DropDelegate {
    let targetClip: TimelineClip
    @Binding var clips: [TimelineClip]
    @Binding var draggedClip: TimelineClip?

    func dropEntered(info: DropInfo) {
        guard
            let draggedClip,
            draggedClip != targetClip,
            let fromIndex = clips.firstIndex(of: draggedClip),
            let toIndex = clips.firstIndex(of: targetClip)
        else { return }

        withAnimation {
            clips.move(
                fromOffsets: IndexSet(integer: fromIndex),
                toOffset: toIndex > fromIndex ? toIndex + 1 : toIndex
            )
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        draggedClip = nil
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }
}

// MARK: - Full Screen Player

private struct FullScreenPlayerView: View {
    let player: AVPlayer
    @Binding var isPresented: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()

            VideoPlayer(player: player)
                .ignoresSafeArea()

            Button(action: { isPresented = false }) {
                Image(systemName: "arrow.down.right.and.arrow.up.left.circle.fill")
                    .font(.title)
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
                    .padding(8)
                    .background(.black.opacity(0.45), in: Circle())
            }
            .padding(.top, 16)
            .padding(.trailing, 16)
        }
    }
}

// MARK: - Audio Schedule Builder

/// Converts a list of (possibly overlapping) AudioRegions into a non-overlapping
/// sequence of volume ramp entries suitable for AVMutableAudioMixInputParameters.
/// Later regions in the input list win when they overlap earlier ones,
/// matching AVFoundation's "last ramp wins" semantics.
private enum AudioScheduler {
    struct Entry {
        let start: Double
        let end: Double
        let startVol: Float
        let endVol: Float
    }

    static func build(from regions: [AudioRegion]) -> [Entry] {
        guard !regions.isEmpty else { return [] }

        // Union of all region boundary times → non-overlapping sub-intervals
        var times = Set<Double>()
        for r in regions { times.insert(r.startTime); times.insert(r.endTime) }
        let sorted = times.sorted()

        var entries: [Entry] = []
        for i in 0..<sorted.count - 1 {
            let segStart = sorted[i], segEnd = sorted[i + 1]
            guard segEnd > segStart else { continue }

            // Last region in list that fully covers [segStart, segEnd] wins
            var winner: AudioRegion? = nil
            for r in regions where r.startTime <= segStart && r.endTime >= segEnd {
                winner = r
            }

            let sv = winner.map { volumeAt(time: segStart, in: $0) } ?? 1.0
            let ev = winner.map { volumeAt(time: segEnd,   in: $0) } ?? 1.0
            entries.append(Entry(start: segStart, end: segEnd, startVol: sv, endVol: ev))
        }
        return entries
    }

    /// Volume at an exact time within a region, honouring fade-in / fade-out.
    static func volumeAt(time: Double, in r: AudioRegion) -> Float {
        let v       = r.volume
        let fadeIn  = min(r.fadeInDuration,  r.duration * 0.45)
        let fadeOut = min(r.fadeOutDuration, r.duration * 0.45)
        let timeIn  = time - r.startTime
        let timeOut = r.endTime - time
        if fadeIn  > 0 && timeIn  < fadeIn  { return v * Float(timeIn  / fadeIn)  }
        if fadeOut > 0 && timeOut < fadeOut { return v * Float(timeOut / fadeOut) }
        return v
    }
}

// MARK: - Waveform Extraction

private enum WaveformLoader {
    // Entry point: uses modern async loadTracks (no semaphore/callback), then
    // offloads the blocking AVAssetReader loop to a GCD thread.
    nonisolated static func extractSamples(from url: URL, targetCount: Int) async -> [Float] {
        let asset = AVURLAsset(url: url)
        guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
              let audioTrack = tracks.first else { return [] }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: WaveformLoader.readSamples(
                    from: asset, track: audioTrack, targetCount: targetCount
                ))
            }
        }
    }

    // Runs entirely on a GCD background thread — no Swift Concurrency inside.
    nonisolated private static func readSamples(from asset: AVURLAsset, track: AVAssetTrack, targetCount: Int) -> [Float] {
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 11025.0
        ]

        guard let reader = try? AVAssetReader(asset: asset) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }

        var allSamples: [Float] = []
        while let sampleBuffer = output.copyNextSampleBuffer() {
            guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let byteCount = CMBlockBufferGetDataLength(blockBuffer)
            let floatCount = byteCount / MemoryLayout<Float32>.stride
            guard floatCount > 0 else { continue }
            var floatBuffer = [Float32](repeating: 0, count: floatCount)
            floatBuffer.withUnsafeMutableBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                _ = CMBlockBufferCopyDataBytes(
                    blockBuffer, atOffset: 0,
                    dataLength: floatCount * MemoryLayout<Float32>.stride,
                    destination: UnsafeMutableRawPointer(base)
                )
            }
            allSamples.append(contentsOf: floatBuffer.map { abs($0) })
        }

        guard allSamples.count >= targetCount else { return allSamples }

        let step = allSamples.count / targetCount
        var downsampled: [Float] = []
        downsampled.reserveCapacity(targetCount)
        var i = 0
        while i < allSamples.count && downsampled.count < targetCount {
            let end = min(i + step, allSamples.count)
            downsampled.append(allSamples[i..<end].max() ?? 0)
            i += step
        }

        let maxVal = downsampled.max() ?? 1
        if maxVal > 0 {
            downsampled = downsampled.map { $0 / maxVal }
        }
        return downsampled
    }
}

// MARK: - ViewModel

@MainActor
final class ConcatEditorViewModel: ObservableObject {
    @Published var player: AVPlayer?
    @Published var clips: [TimelineClip] = []
    @Published var selectedClipID: TimelineClip.ID?
    @Published var duration: Double = 0
    @Published var currentTime: Double = 0
    @Published var statusMessage: String?
    @Published var isExporting = false
    @Published var successMessage: String?
    @Published var isPlaying: Bool = false

    // Audio editing state
    @Published var editingMode: EditingMode = .video
    @Published var pendingAudioStart: Double? = nil
    @Published var selectedAudioRegionID: AudioRegion.ID? = nil
    @Published var waveformSamples: [Float] = []
    @Published var isLoadingWaveform: Bool = false
    /// Remembers the last volume the user set so new regions start from that value.
    var lastUsedVolume: Float = 1.0
    /// Derived from the selected clip's committed regions.
    /// Drives the waveform display and the player audio mix.
    var waveformDisplayRegions: [AudioRegion] {
        guard let selectedClipID, let clip = clip(for: selectedClipID) else { return [] }
        return clip.committedAudioRegions
    }

    var canConcat: Bool { !clips.isEmpty }

    var selectedMarks: [Double] {
        guard let selectedClipID,
              let clip = clips.first(where: { $0.id == selectedClipID })
        else { return [] }
        return clip.marks
    }

    var selectedAudioRegions: [AudioRegion] {
        guard let selectedClipID,
              let clip = clips.first(where: { $0.id == selectedClipID })
        else { return [] }
        return clip.audioRegions
    }

    var currentMarkerIndex: Int? {
        let tolerance = max(frameDuration / 2, 0.01)
        return selectedMarks.firstIndex { abs($0 - currentTime) <= tolerance }
    }

    var canClearCurrentMarker: Bool { currentMarkerIndex != nil }

    var playheadProgress: Double {
        guard duration > 0 else { return 0 }
        return max(0, min(1, currentTime / duration))
    }

    var currentTimeLabel: String { formatTime(currentTime) }

    private var frameDuration: Double = 1.0 / 30.0
    private var timeObserver: Any?
    private var scrubAnchorTime: Double?
    private var playerRateCancellable: AnyCancellable?

    // MARK: - Video Import

    func addVideo(from pickerItem: PhotosPickerItem) async {
        statusMessage = "Loading video from Photos..."
        do {
            guard let data = try await pickerItem.loadTransferable(type: Data.self) else {
                statusMessage = "Unable to read selected video."
                return
            }
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("concat-source-\(UUID().uuidString).mov")
            try data.write(to: tempURL, options: .atomic)
            await addVideo(at: tempURL, preferredName: "Photo clip")
        } catch {
            statusMessage = "Loading failed: \(error.localizedDescription)"
        }
    }

    func addVideo(fromFileURL sourceURL: URL) async {
        statusMessage = "Loading video from Files..."
        let securityScoped = sourceURL.startAccessingSecurityScopedResource()
        defer { if securityScoped { sourceURL.stopAccessingSecurityScopedResource() } }
        do {
            let ext = sourceURL.pathExtension.isEmpty ? "mov" : sourceURL.pathExtension
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("concat-file-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: sourceURL, to: tempURL)
            await addVideo(at: tempURL, preferredName: sourceURL.lastPathComponent)
        } catch {
            statusMessage = "File import failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Clip Management

    func selectClip(_ clipID: TimelineClip.ID) {
        guard let clip = clips.first(where: { $0.id == clipID }) else { return }
        selectedClipID = clip.id
        configurePlayer(for: clip)
        pendingAudioStart = nil
        selectedAudioRegionID = nil
        if editingMode == .audio {
            loadWaveform(for: clip)
        }
    }

    func removeClip(_ clipID: TimelineClip.ID) {
        guard let removedIndex = clips.firstIndex(where: { $0.id == clipID }) else { return }
        let removedClip = clips[removedIndex]
        let wasSelected = selectedClipID == clipID
        clips.remove(at: removedIndex)

        if clips.isEmpty {
            selectedClipID = nil
            player?.pause()
            player = nil
            duration = 0
            currentTime = 0
            waveformSamples = []
            statusMessage = "Removed \(removedClip.displayName). Timeline is now empty."
            return
        }

        if wasSelected {
            let fallbackIndex = min(removedIndex, clips.count - 1)
            selectClip(clips[fallbackIndex].id)
        }
        statusMessage = "Removed \(removedClip.displayName)."
    }

    // MARK: - Playback

    func scrub(with value: DragGesture.Value, timelineWidth: Double) {
        guard duration > 0, timelineWidth > 1 else { return }
        if scrubAnchorTime == nil {
            scrubAnchorTime = currentTime
            player?.pause()
        }
        guard let anchor = scrubAnchorTime else { return }
        let horizontal = value.translation.width
        let vertical = abs(value.translation.height)
        let sensitivity = max(0.08, 1.0 - (vertical / 220.0))
        let secondsPerPoint = duration / timelineWidth
        let target = anchor + (horizontal * secondsPerPoint * sensitivity)
        seek(to: target)
    }

    func endScrub() { scrubAnchorTime = nil }

    func stepFrame(by direction: Int) {
        seek(to: currentTime + (Double(direction) * frameDuration))
    }

    func togglePlayback() {
        guard let player else { return }
        if isPlaying { player.pause() } else { player.play() }
    }

    func goToNextMarker() {
        if editingMode == .audio {
            let times = selectedAudioRegions.flatMap { [$0.startTime, $0.endTime] }.sorted()
            if let next = times.first(where: { $0 > currentTime + 0.01 }) { seek(to: next) }
        } else {
            let marks = selectedMarks
            guard !marks.isEmpty else { return }
            if let next = marks.filter({ $0 > currentTime + 0.01 }).min() { seek(to: next) }
        }
    }

    func goToPreviousMarker() {
        if editingMode == .audio {
            let times = selectedAudioRegions.flatMap { [$0.startTime, $0.endTime] }.sorted()
            if let prev = times.last(where: { $0 < currentTime - 0.01 }) { seek(to: prev) }
        } else {
            let marks = selectedMarks
            guard !marks.isEmpty else { return }
            if let prev = marks.filter({ $0 < currentTime - 0.01 }).max() { seek(to: prev) }
        }
    }

    // MARK: - Video Markers

    func markCurrentTime() {
        guard let selectedClipID else {
            statusMessage = "Select a clip first."
            return
        }
        let precise = (currentTime * 1000).rounded() / 1000
        guard var clip = clip(for: selectedClipID) else { return }
        if let last = clip.marks.last, abs(last - precise) < 0.001 { return }
        clip.marks.append(precise)
        // After each complete start/end pair, sort all pairs by start time so
        // that deletion and re-addition of markers doesn't scramble timeline order.
        if clip.marks.count.isMultiple(of: 2) {
            let pairs = stride(from: 0, to: clip.marks.count, by: 2).map {
                (clip.marks[$0], clip.marks[$0 + 1])
            }
            clip.marks = pairs.sorted { $0.0 < $1.0 }.flatMap { [$0.0, $0.1] }
        }
        updateClip(clip)
        statusMessage = "Marked \(formatTime(precise))"
    }

    // MARK: - Sub-Clip

    var currentMarkPairIndex: Int? {
        let marks = selectedMarks
        guard marks.count >= 2 else { return nil }
        for i in stride(from: 0, to: marks.count - 1, by: 2) {
            if currentTime >= marks[i] - 0.001 && currentTime <= marks[i + 1] + 0.001 {
                return i
            }
        }
        return nil
    }

    var canSubClip: Bool {
        guard editingMode == .video, selectedClipID != nil else { return false }
        return currentMarkPairIndex != nil
    }

    func subClipAtPlayhead() {
        guard
            let selectedClipID,
            var sourceClip = clip(for: selectedClipID),
            let pairStart = currentMarkPairIndex
        else { return }

        let startTime = sourceClip.marks[pairStart]
        let endTime = sourceClip.marks[pairStart + 1]

        // Build the sub-clip: same video file, marks restrict to just this segment.
        var subClip = TimelineClip(
            url: sourceClip.url,
            duration: sourceClip.duration,
            displayName: "\(sourceClip.displayName) [\(formatTime(startTime))–\(formatTime(endTime))]"
        )
        subClip.marks = [startTime, endTime]

        // Remove the pair from the source clip.
        sourceClip.marks.remove(at: pairStart + 1)
        sourceClip.marks.remove(at: pairStart)
        updateClip(sourceClip)

        clips.append(subClip)
        statusMessage = "Sub-clip added: \(subClip.displayName)"
    }

    func removeLastMark() {
        guard let selectedClipID, var clip = clip(for: selectedClipID), !clip.marks.isEmpty else { return }
        clip.marks.removeLast()
        updateClip(clip)
    }

    func clearMarks() {
        guard let selectedClipID, var clip = clip(for: selectedClipID) else { return }
        clip.marks.removeAll()
        updateClip(clip)
    }

    func clearCurrentMarker() {
        guard
            let selectedClipID,
            var clip = clip(for: selectedClipID),
            let markerIndex = currentMarkerIndex,
            clip.marks.indices.contains(markerIndex)
        else { return }
        let removedMark = clip.marks.remove(at: markerIndex)
        updateClip(clip)
        statusMessage = "Removed marker at \(formatTime(removedMark))"
    }

    // MARK: - Audio Markers

    func markAudioPoint() {
        guard let selectedClipID else {
            statusMessage = "Select a clip first."
            return
        }
        let precise = (currentTime * 1000).rounded() / 1000

        if let start = pendingAudioStart {
            guard precise > start + 0.01 else {
                statusMessage = "Mark Out must be after Mark In."
                return
            }
            guard var clip = clip(for: selectedClipID) else { return }
            // Block overlapping active handles — user must clear existing region first.
            if overlapsActiveRegion(start: start, end: precise, in: clip) {
                pendingAudioStart = nil
                statusMessage = "Overlaps an existing region — clear it first, then re-mark."
                return
            }
            var region = AudioRegion(startTime: start, endTime: precise)
            region.volume = lastUsedVolume
            clip.audioRegions.append(region)
            clip.committedAudioRegions = upsertCommitted(clip.committedAudioRegions, with: region)
            updateClip(clip)
            applyAudioMixToPlayer(for: clip)
            selectedAudioRegionID = region.id
            pendingAudioStart = nil
            statusMessage = "Region added: \(formatTime(start)) → \(formatTime(precise))"
        } else {
            guard let clip = clip(for: selectedClipID) else { return }
            // Warn at Mark-In time if the playhead is already inside a live region.
            if clip.audioRegions.contains(where: { precise >= $0.startTime && precise <= $0.endTime }) {
                statusMessage = "Playhead is inside an existing region — clear it first."
                return
            }
            pendingAudioStart = precise
            statusMessage = "Mark In at \(formatTime(precise)). Tap Mark Out to close region."
        }
    }

    func cancelPendingAudioMark() {
        pendingAudioStart = nil
        statusMessage = "Mark In cancelled."
    }

    func removeLastAudioRegion() {
        guard let selectedClipID, var clip = clip(for: selectedClipID), !clip.audioRegions.isEmpty else { return }
        let removed = clip.audioRegions.removeLast()
        clip.committedAudioRegions.removeAll { $0.id == removed.id }
        if selectedAudioRegionID == removed.id { selectedAudioRegionID = nil }
        updateClip(clip)
        applyAudioMixToPlayer(for: clip)
        statusMessage = "Removed last audio region."
    }

    func removeAudioRegion(_ regionID: AudioRegion.ID) {
        guard let selectedClipID, var clip = clip(for: selectedClipID) else { return }
        clip.audioRegions.removeAll { $0.id == regionID }
        clip.committedAudioRegions.removeAll { $0.id == regionID }
        if selectedAudioRegionID == regionID { selectedAudioRegionID = nil }
        updateClip(clip)
        applyAudioMixToPlayer(for: clip)
    }

    func updateAudioRegion(_ region: AudioRegion) {
        guard let selectedClipID, var clip = clip(for: selectedClipID) else { return }
        guard let index = clip.audioRegions.firstIndex(where: { $0.id == region.id }) else { return }
        clip.audioRegions[index] = region
        clip.committedAudioRegions = upsertCommitted(clip.committedAudioRegions, with: region)
        lastUsedVolume = region.volume   // remember for the next new region
        updateClip(clip)
        applyAudioMixToPlayer(for: clip)
    }

    func clearAudioRegions() {
        guard let selectedClipID, var clip = clip(for: selectedClipID) else { return }
        clip.audioRegions.removeAll()
        selectedAudioRegionID = nil
        updateClip(clip)
        // Audio mix and waveformDisplayRegions intentionally kept —
        // clearing region handles doesn't wipe the committed preview.
        statusMessage = "All audio regions cleared."
    }

    func removeSelectedAudioRegion() {
        guard let regionID = selectedAudioRegionID else { return }
        removeAudioRegion(regionID)
    }

    /// Inserts or updates a region in the committed list.
    /// No eviction — overlapping committed regions are intentional:
    /// AVFoundation's "last ramp wins" rule gives narrower later-added regions priority.
    private func upsertCommitted(_ list: [AudioRegion], with region: AudioRegion) -> [AudioRegion] {
        var result = list
        if let idx = result.firstIndex(where: { $0.id == region.id }) {
            result[idx] = region
        } else {
            result.append(region)
        }
        return result
    }

    /// Returns true if [start, end) overlaps any region currently in the active handle list.
    private func overlapsActiveRegion(start: Double, end: Double, in clip: TimelineClip) -> Bool {
        clip.audioRegions.contains { r in
            start < r.endTime && end > r.startTime
        }
    }

    private func applyAudioMixToPlayer(for clip: TimelineClip) {
        let regions = clip.committedAudioRegions
        audioMixTask?.cancel()
        guard let playerItem = currentPlayerItem else { return }
        guard !regions.isEmpty else {
            playerItem.audioMix = nil
            return
        }
        audioMixTask = Task {
            guard !Task.isCancelled else { return }
            guard let asset = playerItem.asset as? AVURLAsset,
                  let tracks = try? await asset.loadTracks(withMediaType: .audio),
                  let audioTrack = tracks.first else { return }
            guard !Task.isCancelled else { return }

            // Build a guaranteed non-overlapping schedule from committed regions.
            // AVFoundation throws NSException for any two overlapping ramp time-ranges.
            let params = AVMutableAudioMixInputParameters(track: audioTrack)
            let schedule = AudioScheduler.build(from: regions)
            for entry in schedule {
                let tS = CMTime(seconds: entry.start, preferredTimescale: 1000)
                let tE = CMTime(seconds: entry.end,   preferredTimescale: 1000)
                params.setVolumeRamp(fromStartVolume: entry.startVol, toEndVolume: entry.endVol,
                                     timeRange: CMTimeRangeFromTimeToTime(start: tS, end: tE))
            }
            if let last = schedule.last {
                params.setVolume(1.0, at: CMTime(seconds: last.end, preferredTimescale: 1000))
            }
            let audioMix = AVMutableAudioMix()
            audioMix.inputParameters = [params]
            playerItem.audioMix = audioMix
        }
    }

    // MARK: - Waveform

    func loadWaveformForSelectedClip() {
        guard let selectedClipID, let clip = clip(for: selectedClipID) else { return }
        loadWaveform(for: clip)
    }

    func loadWaveform(for clip: TimelineClip) {
        guard !isLoadingWaveform else { return }
        isLoadingWaveform = true
        waveformSamples = []
        let url = clip.url
        let clipID = clip.id
        Task {
            let samples = await WaveformLoader.extractSamples(from: url, targetCount: 300)
            guard self.selectedClipID == clipID else { return }
            self.waveformSamples = samples
            self.isLoadingWaveform = false
        }
    }

    // MARK: - Project

    func closeProject() {
        if let timeObserver, let p = player {
            p.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        player?.pause()
        playerRateCancellable?.cancel()
        playerRateCancellable = nil
        player = nil
        clips = []
        selectedClipID = nil
        duration = 0
        currentTime = 0
        isPlaying = false
        statusMessage = nil
        successMessage = nil
        editingMode = .video
        pendingAudioStart = nil
        selectedAudioRegionID = nil
        waveformSamples = []
        isLoadingWaveform = false
    }

    // MARK: - Export

    func concatAllClips() async {
        guard !clips.isEmpty else {
            statusMessage = "Add footage first."
            return
        }

        isExporting = true
        statusMessage = "Concatenating timeline..."
        defer { isExporting = false }

        do {
            let composition = AVMutableComposition()
            guard
                let destinationVideoTrack = composition.addMutableTrack(
                    withMediaType: .video,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                )
            else {
                statusMessage = "No video track available."
                return
            }
            let destinationAudioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )
            let firstAsset = AVURLAsset(url: clips[0].url)
            guard let firstVideoTrack = try await firstAsset.loadTracks(withMediaType: .video).first else {
                statusMessage = "First clip has no video track."
                return
            }
            let firstNaturalSize = try await firstVideoTrack.load(.naturalSize)
            let firstPreferredTransform = try await firstVideoTrack.load(.preferredTransform)
            let renderSize = fittedRenderSize(naturalSize: firstNaturalSize, transform: firstPreferredTransform)

            // Collect per-segment data during the loop; build AVVideoComposition after.
            struct InstructionData {
                let compositionStart: CMTime
                let duration: CMTime
                let transform: CGAffineTransform
            }
            var instructionDataList: [InstructionData] = []

            // Segment placements for audio mix
            struct SegmentPlacement {
                let clip: TimelineClip
                let sourceStart: Double
                let compositionStart: CMTime
                let segmentDuration: Double
            }
            var segmentPlacements: [SegmentPlacement] = []

            var cursor = CMTime.zero
            for clip in clips {
                let asset = AVURLAsset(url: clip.url)
                guard let sourceVideoTrack = try await asset.loadTracks(withMediaType: .video).first else {
                    statusMessage = "A clip has no video track: \(clip.displayName)"
                    return
                }
                let sourceAudioTrack = try await asset.loadTracks(withMediaType: .audio).first
                let sourceNaturalSize = try await sourceVideoTrack.load(.naturalSize)
                let sourcePreferredTransform = try await sourceVideoTrack.load(.preferredTransform)
                let clipDuration = try await asset.load(.duration)
                let ranges: [CMTimeRange]

                if clip.marks.isEmpty {
                    ranges = [CMTimeRange(start: .zero, duration: clipDuration)]
                } else {
                    guard clip.marks.count.isMultiple(of: 2) else {
                        statusMessage = "Marks for \(clip.displayName) must be start/end pairs."
                        return
                    }
                    var builtRanges: [CMTimeRange] = []
                    for idx in stride(from: 0, to: clip.marks.count, by: 2) {
                        let start = CMTime(seconds: clip.marks[idx], preferredTimescale: 1000)
                        let end = CMTime(seconds: clip.marks[idx + 1], preferredTimescale: 1000)
                        let range = CMTimeRangeFromTimeToTime(start: start, end: end)
                        guard range.duration.seconds > 0 else {
                            statusMessage = "Invalid mark pair in \(clip.displayName)."
                            return
                        }
                        builtRanges.append(range)
                    }
                    ranges = builtRanges
                }

                for range in ranges {
                    let segCompositionStart = cursor

                    try destinationVideoTrack.insertTimeRange(range, of: sourceVideoTrack, at: cursor)
                    if let sourceAudioTrack, let destinationAudioTrack {
                        try destinationAudioTrack.insertTimeRange(range, of: sourceAudioTrack, at: cursor)
                    }

                    instructionDataList.append(InstructionData(
                        compositionStart: cursor,
                        duration: range.duration,
                        transform: fittedTransform(
                            naturalSize: sourceNaturalSize,
                            preferredTransform: sourcePreferredTransform,
                            renderSize: renderSize
                        )
                    ))

                    segmentPlacements.append(SegmentPlacement(
                        clip: clip,
                        sourceStart: range.start.seconds,
                        compositionStart: segCompositionStart,
                        segmentDuration: range.duration.seconds
                    ))

                    cursor = cursor + range.duration
                }
            }
            // Build the video composition: use the iOS 26 Configuration API where available,
            // falling back to AVMutableVideoComposition on earlier OS versions.
            let videoComposition: AVVideoComposition
            if #available(iOS 26, *) {
                let instrList = instructionDataList.map { data -> AVVideoCompositionInstruction in
                    var layerConfig = AVVideoCompositionLayerInstruction.Configuration(assetTrack: destinationVideoTrack)
                    layerConfig.setTransform(data.transform, at: data.compositionStart)
                    let layerInstr = AVVideoCompositionLayerInstruction(configuration: layerConfig)
                    let instrConfig = AVVideoCompositionInstruction.Configuration(
                        layerInstructions: [layerInstr],
                        timeRange: CMTimeRange(start: data.compositionStart, duration: data.duration)
                    )
                    return AVVideoCompositionInstruction(configuration: instrConfig)
                }
                let vcConfig = AVVideoComposition.Configuration(
                    frameDuration: CMTime(value: 1, timescale: 30),
                    instructions: instrList,
                    renderSize: renderSize
                )
                videoComposition = AVVideoComposition(configuration: vcConfig)
            } else {
                let mutableVC = AVMutableVideoComposition()
                mutableVC.renderSize = renderSize
                mutableVC.frameDuration = CMTime(value: 1, timescale: 30)
                mutableVC.instructions = instructionDataList.map { data in
                    let instruction = AVMutableVideoCompositionInstruction()
                    instruction.timeRange = CMTimeRange(start: data.compositionStart, duration: data.duration)
                    let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: destinationVideoTrack)
                    layerInstruction.setTransform(data.transform, at: data.compositionStart)
                    instruction.layerInstructions = [layerInstruction]
                    return instruction
                }
                videoComposition = mutableVC
            }

            let exportSession = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
            guard let exportSession else {
                statusMessage = "Cannot create export session."
                return
            }

            // Build audio mix if any clip has audio regions
            let hasAudioRegions = clips.contains { !$0.committedAudioRegions.isEmpty }
            if hasAudioRegions, let destAudioTrack = destinationAudioTrack {
                let params = AVMutableAudioMixInputParameters(track: destAudioTrack)

                // Same non-overlapping schedule approach as the player preview.
                for placement in segmentPlacements {
                    let clipRegions = placement.clip.committedAudioRegions
                    guard !clipRegions.isEmpty else { continue }

                    let schedule = AudioScheduler.build(from: clipRegions)
                    for entry in schedule {
                        // Map clip-local times → placement-relative local times
                        let localStart = entry.start - placement.sourceStart
                        let localEnd   = entry.end   - placement.sourceStart
                        guard localEnd > 0 && localStart < placement.segmentDuration else { continue }

                        let clampedStart = max(0, localStart)
                        let clampedEnd   = min(placement.segmentDuration, localEnd)
                        guard clampedEnd > clampedStart else { continue }

                        // Interpolate volume at clamped clip-local times
                        let span = entry.end - entry.start
                        let s = span > 0 ? Float((clampedStart + placement.sourceStart - entry.start) / span) : 0
                        let e = span > 0 ? Float((clampedEnd   + placement.sourceStart - entry.start) / span) : 1
                        let sv = entry.startVol + (entry.endVol - entry.startVol) * max(0, min(1, s))
                        let ev = entry.startVol + (entry.endVol - entry.startVol) * max(0, min(1, e))

                        let compStart = CMTimeAdd(placement.compositionStart,
                                                  CMTime(seconds: clampedStart, preferredTimescale: 1000))
                        let compEnd   = CMTimeAdd(placement.compositionStart,
                                                  CMTime(seconds: clampedEnd,   preferredTimescale: 1000))
                        params.setVolumeRamp(fromStartVolume: sv, toEndVolume: ev,
                                             timeRange: CMTimeRangeFromTimeToTime(start: compStart, end: compEnd))
                    }
                    // Reset to unity after the last scheduled interval for this placement
                    if let last = schedule.last {
                        let lastLocal = min(placement.segmentDuration, last.end - placement.sourceStart)
                        if lastLocal > 0 {
                            let resetT = CMTimeAdd(placement.compositionStart,
                                                   CMTime(seconds: lastLocal, preferredTimescale: 1000))
                            params.setVolume(1.0, at: resetT)
                        }
                    }
                }

                let audioMix = AVMutableAudioMix()
                audioMix.inputParameters = [params]
                exportSession.audioMix = audioMix
            }

            let outputType: AVFileType = exportSession.supportedFileTypes.contains(.mp4) ? .mp4 : .mov
            let filename = "video_\(Int(Date().timeIntervalSince1970)).\(outputType.fileExtension)"
            let outputURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: outputURL.path) {
                try FileManager.default.removeItem(at: outputURL)
            }

            exportSession.shouldOptimizeForNetworkUse = true
            exportSession.videoComposition = videoComposition
            try await exportSession.export(to: outputURL, as: outputType)
            try await saveToPhotoLibrary(videoURL: outputURL, originalFilename: filename)
            statusMessage = "Saved concatenated video to your Photos gallery."
            successMessage = "Your concatenated video was saved to Photos as \(filename)."
        } catch {
            statusMessage = "Concat failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Utilities

    func formatTime(_ seconds: Double) -> String {
        let safe = max(0, seconds)
        let totalMilliseconds = Int((safe * 1000).rounded())
        let hours = totalMilliseconds / 3_600_000
        let minutes = (totalMilliseconds / 60_000) % 60
        let secs = (totalMilliseconds / 1000) % 60
        let ms = totalMilliseconds % 1000
        return String(format: "%02d:%02d:%02d.%03d", hours, minutes, secs, ms)
    }

    private func addVideo(at url: URL, preferredName: String?) async {
        do {
            let asset = AVURLAsset(url: url)
            let seconds = try await asset.load(.duration).seconds
            let clip = TimelineClip(
                url: url,
                duration: max(0, seconds),
                displayName: preferredName ?? url.lastPathComponent
            )
            clips.append(clip)
            statusMessage = "Added \(clip.displayName). Drag timeline clips to reorder."
            if selectedClipID == nil { selectClip(clip.id) }
        } catch {
            statusMessage = "Reading clip failed: \(error.localizedDescription)"
        }
    }

    private var currentPlayerItem: AVPlayerItem?
    private var audioMixTask: Task<Void, Never>?

    private func configurePlayer(for clip: TimelineClip) {
        let asset = AVURLAsset(url: clip.url)
        let playerItem = AVPlayerItem(asset: asset)
        currentPlayerItem = playerItem
        let player = AVPlayer(playerItem: playerItem)
        setupTimeObserver(for: player)
        playerRateCancellable?.cancel()
        playerRateCancellable = player.publisher(for: \.rate)
            .receive(on: RunLoop.main)
            .sink { [weak self] rate in
                self?.isPlaying = rate > 0
            }
        self.player = player
        self.duration = clip.duration
        self.currentTime = 0
        self.isPlaying = false
        waveformSamples = []
        audioMixTask?.cancel()
        audioMixTask = nil

        Task {
            let tracks = try? await asset.loadTracks(withMediaType: .video)
            let nominalFrameRate = try? await tracks?.first?.load(.nominalFrameRate)
            let fps = Double((nominalFrameRate ?? 30))
            frameDuration = fps > 0 ? 1.0 / fps : 1.0 / 30.0
        }
    }

    private func clip(for id: TimelineClip.ID) -> TimelineClip? {
        clips.first(where: { $0.id == id })
    }

    private func updateClip(_ updated: TimelineClip) {
        guard let index = clips.firstIndex(where: { $0.id == updated.id }) else { return }
        clips[index] = updated
    }

    private func fittedRenderSize(naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let oriented = orientedBounds(naturalSize: naturalSize, transform: transform)
        return CGSize(
            width: max(2, Int(abs(oriented.width).rounded()).evened),
            height: max(2, Int(abs(oriented.height).rounded()).evened)
        )
    }

    private func fittedTransform(naturalSize: CGSize, preferredTransform: CGAffineTransform, renderSize: CGSize) -> CGAffineTransform {
        let oriented = orientedBounds(naturalSize: naturalSize, transform: preferredTransform)
        let normalized = preferredTransform.concatenating(
            CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY)
        )
        let sourceSize = CGSize(width: abs(oriented.width), height: abs(oriented.height))
        guard sourceSize.width > 0, sourceSize.height > 0 else { return preferredTransform }
        let scale = min(renderSize.width / sourceSize.width, renderSize.height / sourceSize.height)
        let scaledWidth = sourceSize.width * scale
        let scaledHeight = sourceSize.height * scale
        let xOffset = (renderSize.width - scaledWidth) / 2
        let yOffset = (renderSize.height - scaledHeight) / 2
        return normalized
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: xOffset, y: yOffset))
    }

    private func orientedBounds(naturalSize: CGSize, transform: CGAffineTransform) -> CGRect {
        CGRect(origin: .zero, size: naturalSize).applying(transform)
    }

    private func setupTimeObserver(for player: AVPlayer) {
        if let timeObserver, let oldPlayer = self.player {
            oldPlayer.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        let interval = CMTime(seconds: 0.02, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                self?.currentTime = max(0, time.seconds)
            }
        }
    }

    private func seek(to seconds: Double) {
        let clamped = max(0, min(duration, seconds))
        let time = CMTime(seconds: clamped, preferredTimescale: 1000)
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
    }

    private func saveToPhotoLibrary(videoURL: URL, originalFilename: String) async throws {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        let authorized: PHAuthorizationStatus
        if status == .notDetermined {
            authorized = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        } else {
            authorized = status
        }
        guard authorized == .authorized || authorized == .limited else {
            throw ConcatError.photoPermissionDenied
        }
        try await PHPhotoLibrary.shared().performChangesAsync {
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.originalFilename = originalFilename
            request.addResource(with: .video, fileURL: videoURL, options: options)
        }
    }
}

// MARK: - Error

enum ConcatError: LocalizedError {
    case photoPermissionDenied

    var errorDescription: String? {
        switch self {
        case .photoPermissionDenied:
            return "Photos permission is required to save your concatenated video."
        }
    }
}

// MARK: - Extensions

private extension PHPhotoLibrary {
    func performChangesAsync(_ changeBlock: @escaping () -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            performChanges(changeBlock) { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: ConcatError.photoPermissionDenied)
                }
            }
        }
    }
}

private extension AVFileType {
    var fileExtension: String {
        switch self {
        case .mp4: return "mp4"
        case .mov: return "mov"
        default: return "mp4"
        }
    }
}

private extension Int {
    var evened: CGFloat {
        CGFloat(isMultiple(of: 2) ? self : (self + 1))
    }
}

#Preview {
    ContentView()
}
