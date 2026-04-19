# Medium Node -- GhostNode App

## Personal Developer Knowledge Archive System

------------------------------------------------------------------------

# Vision

Medium Node is a private, developer-focused reading vault inside
GhostNode.

It is designed to be: - A personal knowledge archive - A dev-focused
reading system - A Medium alternative reader - A "developer Kindle" -
Fully offline-capable

This system is for long-term knowledge preservation and structured
access.

------------------------------------------------------------------------

# Core Architecture

Medium Node consists of two main components:

## 1. Downloader

Responsible for: - Fetching Medium articles via freedium mirror -
Cleaning and preparing HTML - Downloading assets for offline usage -
Saving structured archive folder with metadata

## 2. Viewer

Responsible for: - Rendering temporary articles (no save) - Rendering
saved offline articles - Injecting dynamic CSS - Supporting search and
tagging - Providing enhanced reading experience

------------------------------------------------------------------------

# Storage Strategy (Approved)

Each article is stored inside its own folder.

Example structure:

MediumArchive/ /10-claude-code-commands/ index.html metadata.json
/assets/ cover.jpg img1.png img2.png

This structure ensures: - Clean organization - True offline capability -
Future extensibility - Easy deletion and backup

------------------------------------------------------------------------

# Metadata JSON Structure

Each saved article includes metadata.json:

{ "title": "...", "author": "...", "original_url": "...", "saved_at":
"...", "reading_time": 8, "tags": \["ai", "claude", "dev"\],
"cover_image": "assets/cover.jpg", "word_count": 1800 }

Metadata enables: - Tag filtering - Full archive search - Sorting by
date - Reading time display - Future analytics

------------------------------------------------------------------------

# Temporary View Mode (Case 1)

Flow: 1. User pastes Medium URL 2. App fetches article via freedium 3.
HTML is loaded into WKWebView 4. CSS is injected dynamically 5. User
reads 6. Optional "Download" button available

No permanent storage unless user chooses to save.

------------------------------------------------------------------------

# Saved View Mode (Case 2)

Flow: 1. User selects article from archive 2. index.html is loaded
locally 3. CSS injected dynamically 4. Images load from local /assets
folder 5. Fully offline experience

------------------------------------------------------------------------

# True Offline Implementation

During download process:

1.  Parse HTML
2.  Extract all `<img src="...">`{=html}
3.  Download each image
4.  Store in /assets folder
5.  Rewrite src paths to local relative paths

Result: - No remote dependencies - Works in airplane mode - Fully
self-contained archive

------------------------------------------------------------------------

# CSS Injection Strategy (Dynamic)

Do NOT permanently modify saved HTML.

Instead inject CSS at runtime via WKWebView:

-   Light / Dark mode support
-   Hide unwanted elements (cards, junk)
-   Improve typography
-   Enhance code blocks

Benefits: - Original HTML preserved - Theme easily swappable - Safer
long-term maintenance

------------------------------------------------------------------------

# Code Block Enhancements

Enhance developer experience:

-   Monospace font improvements
-   Line spacing adjustments
-   Optional line numbers
-   Copy-to-clipboard button
-   Better horizontal scrolling behavior

Goal: Make code blocks better than original Medium.

------------------------------------------------------------------------

# Search & Tag System

At save time: - Extract tags if available - Allow manual tag addition -
Index article text

Search capabilities: - Search by title - Search by tag - Full-text
search (future upgrade) - Sort by saved date - Sort by reading time

------------------------------------------------------------------------

# Reading Progress (Future Enhancement)

Optional feature:

Store: - Scroll position - Percentage completed - Last opened timestamp

Can be stored in metadata.json or internal app database.

------------------------------------------------------------------------

# Advanced Future Direction (Optional Phase 2)

Instead of storing raw HTML: - Parse structured content - Store content
as JSON blocks - Render using custom template engine

This allows: - Total design control - Long-term resilience -
Cross-platform rendering

Not required for MVP.

------------------------------------------------------------------------

# Design Philosophy

Medium Node is not a scraper. It is a personal knowledge preservation
engine.

Core principles: - Simplicity - Offline-first - Developer-centric -
Minimal UI noise - Long-term archive durability

------------------------------------------------------------------------

# MVP Scope Summary

Must Have: - HTML download - Metadata JSON - Asset rewriting -
Folder-per-article structure - Dynamic CSS injection - Tag filtering - Code copy buttons

Nice to Have: -Reading progress - Full-text search

------------------------------------------------------------------------

End of Specification.
