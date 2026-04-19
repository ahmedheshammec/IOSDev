
//
//  SupportingSheets.swift
//  VaultTok
//
//  Bottom-bar destination sheets: Collections, Tags browser, Settings.
//
//  ForEach uses NamedItem (Identifiable wrapper) throughout to sidestep the
//  SwiftUI 7 / iOS 26 Binding<C> overload-resolution bug.  Where the ForEach
//  is the sole expression in its result-builder scope, the closure parameter
//  is explicitly typed as (item: NamedItem) so the compiler cannot mistake
//  [NamedItem] for Binding<C>.
//
//  Phase 5 additions:
//  • Tapping a tag row  → fullScreenCover with a filtered FeedView.
//  • Tapping a collection row → fullScreenCover with a filtered FeedView.
//
//  Phase 7 additions:
//  • SettingsView: real Auto-advance toggle backed by UserDefaults.
//

import SwiftUI

// Thin Identifiable wrapper for plain String items.
private struct NamedItem: Identifiable {
    let id: String
}

// MARK: - Collections

struct CollectionsSheetView: View {

    @Environment(\.dismiss) private var dismiss
    @State private var store    = MetadataStore.shared
    @State private var newName  = ""

    // Phase 5 — filtered feed
    @State private var showFilteredFeed = false
    @State private var filteredIDs: [String] = []
    @State private var filteredTitle = ""

    private var colItems: [NamedItem] { store.allCollections.map { NamedItem(id: $0) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    let cols = colItems
                    if cols.isEmpty {
                        Text("No collections yet")
                            .foregroundStyle(.secondary)
                    } else {
                        // Explicit (item: NamedItem) prevents Binding<C> overload selection.
                        ForEach(cols) { (item: NamedItem) in
                            let col = item.id
                            let count = store.videosInCollection(col).count
                            Button {
                                let ids = store.videosInCollection(col)
                                guard !ids.isEmpty else { return }
                                filteredIDs   = ids
                                filteredTitle = col
                                showFilteredFeed = true
                            } label: {
                                HStack {
                                    Label(col, systemImage: "folder.fill")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(count) video\(count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.deleteCollection(col)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    Label("My Collections", systemImage: "folder.fill")
                }

                Section {
                    HStack {
                        TextField("Collection name", text: $newName)
                            .onSubmit { commitCollection() }
                        Button("Create", action: commitCollection)
                            .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("New Collection")
                } footer: {
                    Text("Add videos to a collection using the Tag button on any video.")
                }
            }
            .navigationTitle("Collections")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showFilteredFeed) {
            FeedView(
                identifiers: filteredIDs,
                filterTitle: filteredTitle,
                onDismiss: { showFilteredFeed = false }
            )
        }
    }

    private func commitCollection() {
        store.createCollection(newName)
        newName = ""
    }
}

// MARK: - Tags browser

struct TagsBrowserView: View {

    @Environment(\.dismiss) private var dismiss
    @State private var store = MetadataStore.shared

    // Phase 5 — filtered feed
    @State private var showFilteredFeed = false
    @State private var filteredIDs: [String] = []
    @State private var filteredTitle = ""

    private var tagItems: [NamedItem] { store.allTags.map { NamedItem(id: $0) } }

    var body: some View {
        NavigationStack {
            let items = tagItems
            Group {
                if items.isEmpty {
                    ContentUnavailableView(
                        "No Tags Yet",
                        systemImage: "tag.slash",
                        description: Text("Tag videos using the tag button in the feed.")
                    )
                } else {
                    List {
                        // Explicit (item: NamedItem) prevents Binding<C> overload.
                        ForEach(items) { (item: NamedItem) in
                            let tag   = item.id
                            let count = store.videosWithTag(tag).count
                            Button {
                                let ids = store.videosWithTag(tag)
                                guard !ids.isEmpty else { return }
                                filteredIDs   = ids
                                filteredTitle = "#\(tag)"
                                showFilteredFeed = true
                            } label: {
                                HStack {
                                    Label("#\(tag)", systemImage: "tag.fill")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Text("\(count) video\(count == 1 ? "" : "s")")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fullScreenCover(isPresented: $showFilteredFeed) {
            FeedView(
                identifiers: filteredIDs,
                filterTitle: filteredTitle,
                onDismiss: { showFilteredFeed = false }
            )
        }
    }
}

// MARK: - Settings

struct SettingsView: View {

    @Environment(\.dismiss) private var dismiss
    @AppStorage("vaulttok.autoadvance") private var autoAdvance = false
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            List {

                // Phase 7 — Auto-advance (replaces "coming in Phase 7" placeholder)
                Section {
                    Toggle(isOn: $autoAdvance) {
                        Label("Auto-advance", systemImage: "arrow.right.circle")
                    }
                } header: {
                    Text("Playback")
                } footer: {
                    Text("Automatically play the next video when the current one finishes. Turn off to loop the current video.")
                }

                Section {
                    Button("Clear All Metadata", role: .destructive) {
                        showClearConfirm = true
                    }
                } footer: {
                    Text("Removes all tags, notes, ratings, and collections stored in VaultTok. Your videos and Photos library are not affected.")
                }

                Section("About") {
                    LabeledContent("App", value: "VaultTok")
                    LabeledContent("Build", value: "Debug · Phases 1–7")
                    Label("All videos stay on your device", systemImage: "lock.shield.fill")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                "Clear all metadata?",
                isPresented: $showClearConfirm,
                titleVisibility: .visible
            ) {
                Button("Clear Everything", role: .destructive) {
                    UserDefaults.standard.removeObject(forKey: "vaulttok.metadata.v1")
                    UserDefaults.standard.removeObject(forKey: "vaulttok.collections.v1")
                }
            } message: {
                Text("Tags, notes, ratings, and collections will be deleted. This cannot be undone.")
            }
        }
    }
}
