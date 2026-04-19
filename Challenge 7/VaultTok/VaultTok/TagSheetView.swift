
//
//  TagSheetView.swift
//  VaultTok
//
//  Phase 4 — tag, note, and rating editor for a single video.
//
//  SwiftUI 7 / iOS 26 ForEach Binding<C> overload bug — root cause and fix:
//
//  SwiftUI 7 introduced a family of "in-place editing" ForEach overloads:
//      ForEach<C>(_ data: Binding<C>, content: (Binding<C.Element>) -> Content)
//      ForEach<C>(_ data: Binding<C>, id: KeyPath<C.Element,ID>, content: ...)
//  In certain result-builder scopes the compiler mis-scores these as more
//  specific than the Identifiable / explicit-id overloads, producing:
//      "cannot convert value of type '[T]' to expected argument type 'Binding<C>'"
//
//  Fix: declare the closure parameter with an explicit concrete type:
//      ForEach(items) { (item: NamedItem) in … }
//  The compiler must then reject every Binding<C> overload because
//  Binding<C.Element> ≠ NamedItem, leaving only the correct overload.
//
//  Additionally, wrapping ForEach in an if/else (→ buildEither context) and
//  using a local `let` binding before it both mirror the pattern used in the
//  working Tags section and add redundant disambiguation.
//

import SwiftUI

// MARK: - NamedItem

private struct NamedItem: Identifiable {
    let id: String
}

// MARK: - CollectionRowList
//
// Isolated view so the ForEach is in a simpler result-builder scope.
// The closure parameter is explicitly typed as (item: NamedItem) — the key
// fix that prevents the compiler from choosing any Binding<C> overload.

private struct CollectionRowList: View {

    let items: [NamedItem]
    let meta: VideoMeta
    let assetID: String

    var body: some View {
        // Local let + if/else mirror the Tags section pattern for belt-and-suspenders.
        let localItems = items
        if localItems.isEmpty {
            EmptyView()
        } else {
            // Explicit (item: NamedItem) parameter type is the critical fix:
            // Binding<C.Element> ≠ NamedItem → Binding<C> overloads are rejected.
            ForEach(localItems) { (item: NamedItem) in
                let col = item.id
                Button {
                    if meta.collections.contains(col) {
                        MetadataStore.shared.removeFromCollection(col, id: assetID)
                    } else {
                        MetadataStore.shared.addToCollection(col, id: assetID)
                    }
                } label: {
                    HStack {
                        Label(col, systemImage: "folder.fill")
                            .foregroundStyle(.primary)
                        Spacer()
                        if meta.collections.contains(col) {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - TagSheetView

struct TagSheetView: View {

    let assetID: String
    @Environment(\.dismiss) private var dismiss
    @State private var store = MetadataStore.shared
    @State private var newTag = ""

    private var meta: VideoMeta       { store.meta(for: assetID) }
    private var tagItems: [NamedItem] { store.meta(for: assetID).tags.map { NamedItem(id: $0) } }
    private var colItems: [NamedItem] { store.allCollections.map { NamedItem(id: $0) } }

    var body: some View {
        NavigationStack {
            List {

                // MARK: Tags
                // ForEach(items) works: the HStack{TextField,Button} sibling at
                // Section scope provides enough context for the correct overload.
                Section {
                    let items = tagItems
                    if items.isEmpty {
                        Text("No tags yet")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(items) { item in
                            let tag = item.id
                            HStack {
                                Label("#\(tag)", systemImage: "tag")
                                Spacer()
                                Button {
                                    store.removeTag(tag, from: assetID)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.red.opacity(0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack {
                        TextField("Add tag (e.g. funny, recipe)", text: $newTag)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit { commitTag() }
                        Button("Add", action: commitTag)
                            .disabled(newTag.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Label("Tags", systemImage: "tag.fill")
                }

                // MARK: Rating
                Section {
                    HStack(spacing: 12) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= meta.rating ? "star.fill" : "star")
                                .font(.title2)
                                .foregroundStyle(star <= meta.rating ? .yellow : .secondary)
                                .onTapGesture {
                                    store.setRating(star == meta.rating ? 0 : star, for: assetID)
                                }
                        }
                        Spacer()
                        if meta.rating > 0 {
                            Text("\(meta.rating) star\(meta.rating == 1 ? "" : "s")")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Label("Rating", systemImage: "star.fill")
                }

                // MARK: Note
                Section {
                    TextField(
                        "Add a note…",
                        text: Binding(
                            get: { meta.note },
                            set: { store.setNote($0, for: assetID) }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(3...8)
                } header: {
                    Label("Note", systemImage: "note.text")
                }

                // MARK: Collections
                // Empty-state check lives in the Section (not in CollectionRowList)
                // so CollectionRowList always receives a non-empty array and its
                // body is a clean if/else { ForEach } with no edge cases.
                Section {
                    if colItems.isEmpty {
                        Text("No collections yet. Create one in the Collections tab.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        CollectionRowList(
                            items: colItems,
                            meta: meta,
                            assetID: assetID
                        )
                    }
                } header: {
                    Label("Collections", systemImage: "folder")
                }
            }
            .navigationTitle("Organize Video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func commitTag() {
        store.addTag(newTag, to: assetID)
        newTag = ""
    }
}
