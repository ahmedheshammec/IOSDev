
//
//  FeedView.swift
//  VaultTok
//
//  Vertical-paging feed with TikTok-style overlays:
//   • Right side  — SideActionsView (❤️ 🏷 ↑ 🗑)  icons moved up, no labels
//   • Centre      — play / pause indicator (Phase 6)
//   • Bottom      — scrubbable progress bar + BottomBarView
//
//  Phase 5: accepts optional filterTitle + onDismiss for tag/collection feeds.
//  Phase 6: long-press context menu on any video cell (quick actions).
//  Phase 7: wires VideoPlayerModel.onVideoEnd → auto-advance.
//  Phase 8: windowed AVPlayer management (preload/unload around current position).
//           Auto-skip videos that fail to load (loadFailed == true).
//
//  Bug fix: handleDelete() and context-menu delete both call model.pause()
//  BEFORE viewModel.remove(id:) so the player is silenced before its model
//  reference is dropped from the array.
//

import SwiftUI

struct FeedView: View {

    // MARK: - Filter-mode config (nil = normal home feed)
    let filterTitle: String?
    let onDismiss: (() -> Void)?

    @State private var viewModel: FeedViewModel
    @State private var currentID: String?
    @State private var selectedTab: BottomTab = .home

    // Phase 6 — play / pause indicator
    @State private var showPlayIcon     = false
    @State private var playIconIsPaused = false

    // Phase 6 — long-press context menu sheets / dialogs
    @State private var ctxModel: VideoPlayerModel?
    @State private var showCtxTagSheet      = false
    @State private var showCtxShare         = false
    @State private var ctxShareURL: URL?
    @State private var showCtxDeleteConfirm = false

    // Bottom-bar sheet presentation (normal mode only)
    @State private var showCollections = false
    @State private var showTags        = false
    @State private var showSettings    = false

    init(
        identifiers: [String],
        filterTitle: String?     = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        _viewModel       = State(initialValue: FeedViewModel(identifiers: identifiers))
        self.filterTitle = filterTitle
        self.onDismiss   = onDismiss
    }

    private var currentModel: VideoPlayerModel? {
        guard let id = currentID else { return nil }
        return viewModel.model(for: id)
    }

    private var isFilterMode: Bool { onDismiss != nil }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {

            // ── 1. Full-screen paging scroll ───────────────────────────────
            scrollFeed

            // ── 2. Play / pause indicator (Phase 6) ────────────────────────
            if showPlayIcon {
                Image(systemName: playIconIsPaused ? "pause.fill" : "play.fill")
                    .font(.system(size: 64, weight: .medium))
                    .foregroundStyle(.white.opacity(0.80))
                    .shadow(color: .black.opacity(0.35), radius: 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 1.15)))
            }

            // ── 3. Right-side action buttons ───────────────────────────────
            if let model = currentModel, !model.loadFailed {
                HStack(spacing: 0) {
                    Spacer()
                    SideActionsView(model: model, onDelete: handleDelete)
                        .padding(.trailing, 12)
                        .padding(.bottom, isFilterMode ? 60 : 130)
                }
            }

            // ── 4. Scrubbable progress bar + bottom nav ────────────────────
            VStack(spacing: 0) {
                if let model = currentModel, !model.loadFailed {
                    ProgressBar(
                        progress: model.progress,
                        onSeek: { model.seek(to: $0) }
                    )
                }
                if !isFilterMode {
                    BottomBarView(selectedTab: $selectedTab, onReshuffle: handleReshuffle)
                }
            }

            // ── 5. Filter-mode header (close button + title) ───────────────
            if isFilterMode {
                filterHeader
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .ignoresSafeArea(edges: .bottom)

        // Bottom-bar navigation (normal mode)
        .onChange(of: selectedTab) { _, tab in
            switch tab {
            case .collections: showCollections = true;  selectedTab = .home
            case .tags:        showTags        = true;  selectedTab = .home
            case .settings:    showSettings    = true;  selectedTab = .home
            case .shuffle:     handleReshuffle();       selectedTab = .home
            case .home:        break
            }
        }
        .sheet(isPresented: $showCollections) { CollectionsSheetView() }
        .sheet(isPresented: $showTags)        { TagsBrowserView() }
        .sheet(isPresented: $showSettings)    { SettingsView() }

        // Phase 6 — context-menu sheets / dialogs
        .sheet(isPresented: $showCtxTagSheet) {
            if let m = ctxModel { TagSheetView(assetID: m.id) }
        }
        .sheet(isPresented: $showCtxShare) {
            if let url = ctxShareURL { ShareSheet(items: [url]) }
        }
        .confirmationDialog(
            "Move to Recently Deleted?",
            isPresented: $showCtxDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete Video", role: .destructive) {
                guard let m = ctxModel else { return }
                Task {
                    m.pause()
                    await m.deleteFromLibrary()
                    if currentID == m.id { handleDelete() }
                    else { viewModel.remove(id: m.id) }
                }
            }
        } message: {
            Text("This video will be moved to Recently Deleted in Photos.")
        }

        // Phase 6 — show play/pause icon on toggle
        .onChange(of: currentModel?.isPlaying) { _, isPlaying in
            guard let isPlaying else { return }
            playIconIsPaused = !isPlaying
            withAnimation(.easeIn(duration: 0.07)) { showPlayIcon = true }
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeOut(duration: 0.25)) { showPlayIcon = false }
            }
        }

        // Phase 7 — auto-advance when a video reaches its natural end
        .onChange(of: viewModel.wantsAdvance) { _, fromID in
            guard let fromID else { return }
            viewModel.wantsAdvance = nil
            if let nextID = viewModel.nextID(after: fromID) {
                currentID = nextID
            }
        }

        // Phase 8 — auto-skip failed videos
        .onChange(of: currentModel?.loadFailed) { _, failed in
            guard failed == true else { return }
            // Brief pause so the error state is visible, then skip
            Task {
                try? await Task.sleep(for: .milliseconds(800))
                if let id = currentID, viewModel.model(for: id)?.loadFailed == true {
                    if let nextID = viewModel.nextID(after: id) {
                        currentID = nextID
                    }
                }
            }
        }
    }

    // MARK: - Filter header

    @ViewBuilder
    private var filterHeader: some View {
        HStack {
            Button { onDismiss?() } label: {
                Image(systemName: "chevron.left.circle.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.5), radius: 4)
            }
            Spacer()
            if let title = filterTitle {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 3)
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.left.circle.fill")
                .font(.system(size: 26))
                .opacity(0)   // invisible balance weight
        }
        .padding(.horizontal, 16)
        .padding(.top, 56)
    }

    // MARK: - Scroll feed

    private var scrollFeed: some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(viewModel.models) { model in
                    VideoCell(model: model)
                        .containerRelativeFrame([.horizontal, .vertical])
                        .id(model.id)
                        // ── Phase 6: long-press quick actions ──────────────
                        .contextMenu {
                            // ❤️ Favorite
                            Button {
                                Task { await model.toggleFavorite() }
                            } label: {
                                Label(
                                    model.isFavorite ? "Unfavorite" : "Favorite",
                                    systemImage: model.isFavorite ? "heart.slash" : "heart.fill"
                                )
                            }

                            // 🏷 Tag & Organize
                            Button {
                                ctxModel = model
                                showCtxTagSheet = true
                            } label: {
                                Label("Tag & Organize", systemImage: "tag")
                            }

                            // ↑ Share
                            Button {
                                ctxModel = model
                                Task {
                                    ctxShareURL = await model.videoURL()
                                    if ctxShareURL != nil { showCtxShare = true }
                                }
                            } label: {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }

                            Divider()

                            // 🗑 Delete
                            Button(role: .destructive) {
                                ctxModel = model
                                showCtxDeleteConfirm = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $currentID, anchor: .center)
        .ignoresSafeArea()
        .background(Color.black)
        .onChange(of: currentID) { oldID, newID in
            // ── Tear down old video ────────────────────────────────────────
            if let old = oldID {
                viewModel.pause(id: old)
                viewModel.model(for: old)?.onVideoEnd = nil
            }
            // ── Set up new video ───────────────────────────────────────────
            if let new = newID {
                viewModel.model(for: new)?.onVideoEnd = { [id = new] in
                    viewModel.requestAdvance(from: id)
                }
                viewModel.play(id: new)

                // Phase 8 — manage AVPlayer window around the new position
                viewModel.manageWindow(around: new)
            }
        }
        .onAppear {
            guard currentID == nil, let first = viewModel.firstID else { return }
            currentID = first
            viewModel.model(for: first)?.onVideoEnd = { [id = first] in
                viewModel.requestAdvance(from: id)
            }
            viewModel.play(id: first)
            // Phase 8 — preload first few videos immediately
            viewModel.manageWindow(around: first)
        }
    }

    // MARK: - Actions

    private func handleDelete() {
        guard let id = currentID else { return }
        // CRITICAL: pause BEFORE remove so audio stops immediately.
        viewModel.model(for: id)?.pause()
        viewModel.model(for: id)?.onVideoEnd = nil
        if let nextID = viewModel.remove(id: id) {
            currentID = nextID
            viewModel.play(id: nextID)
        } else {
            currentID = nil
        }
    }

    private func handleReshuffle() {
        if let id = currentID { viewModel.pause(id: id) }
        viewModel.reshuffle()
        currentID = viewModel.firstID
        if let id = currentID {
            viewModel.play(id: id)
            viewModel.manageWindow(around: id)
        }
    }
}
