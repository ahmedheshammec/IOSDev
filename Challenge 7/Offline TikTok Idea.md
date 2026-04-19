# VaultTok --- Product & Technical Specification

## Overview

VaultTok is an **offline TikTok-style video feed** that plays videos
from the user's **iPhone Photos library**.\
Instead of browsing videos chronologically in the Photos app, VaultTok
provides a **randomized swipe feed** that helps users rediscover saved
videos over time.

The core philosophy:

> "The infinite scroll you already own."

The app works **completely offline**, uses the user's existing videos,
and introduces powerful organization tools such as **tags, ratings,
notes, collections, and smart playlists**.

------------------------------------------------------------------------

# Core Concept

Users often save many videos from apps like TikTok, Instagram, WhatsApp,
etc.
Over time these videos accumulate in the Photos app and become hard to
rediscover.

VaultTok solves this by:

-   Creating a **TikTok-style vertical swipe feed**
-   Playing videos from the **local photo library**
-   Randomizing playback
-   Preventing repetition until all videos have been shown
-   Allowing users to **tag, rate, and organize videos**

------------------------------------------------------------------------

# Main Features

## Offline Feed

-   Works completely offline
-   Uses videos from Photos library
-   No internet connection required

## TikTok Style UI

Vertical swipe interface:

Swipe up → next video\
Swipe down → previous video

Video automatically loops.

Optional setting in the settings page of the app:

    Auto Swipe
    ON / OFF

When enabled: - After video finishes - Automatically swipes to next
video

------------------------------------------------------------------------

# Import Flow

First Launch:

1.  App requests Photos permission
2.  Scans video assets from Photos library
3.  Displays loading screen

Example UI:

    Loading your feed...
    Scanning your videos
    Building shuffle queue

Important rule:

Videos are **NOT copied** into the app.

VaultTok stores only:

    PHAsset.localIdentifier

The video remains inside the Photos library.

Benefits:

-   No duplicated storage
-   Fast import
-   Small app database

------------------------------------------------------------------------

# Feed Algorithm

VaultTok uses a **deck shuffle algorithm**.

Goal: No video repetition until every video has been shown.

Process:

1.  Fetch all video identifiers
2.  Shuffle the list
3.  Play sequentially
4.  When list ends → reshuffle

Pseudo logic:

    videos = fetchAllVideos()
    shuffled = shuffle(videos)
    
    currentIndex = 0
    
    nextVideo = shuffled[currentIndex]
    currentIndex += 1
    
    if currentIndex == shuffled.count:
        shuffled = shuffle(videos)
        currentIndex = 0

This guarantees:

-   True randomness
-   No repetition
-   Smooth playback experience

------------------------------------------------------------------------

# Video Playback System

Memory strategy:

Only **3 videos loaded at once**

    Previous
    Current
    Next

When user swipes:

-   Previous released from memory
-   Next loaded

Benefits:

-   Smooth scrolling
-   Low memory usage
-   TikTok-like performance

------------------------------------------------------------------------

# Continue Where You Left Off

VaultTok stores:

    currentVideoID
    currentShuffleIndex

When reopening the app:

-   Resume at the last watched video
-   Do not reshuffle automatically

------------------------------------------------------------------------

# Collections

Collections allow users to group videos inside VaultTok.

Examples:

    Memes
    Recipes
    Gym
    Important

Collections are **app-only** (not automatically synced with Photos).

Optional action:

    Export Collection → Photos Album

------------------------------------------------------------------------

# Tags

Users can tag videos for organization.

Example tags:

    #recipes
    #funny
    #coding
    #important

Features:

-   Tag search
-   Tag-based feeds
-   Random playback within tag

------------------------------------------------------------------------

# Quick Tagging

Long press video → Quick actions

    Add Tag
    Rate Video
    Add Note
    Add to Collection
    Share

Fast workflow encourages organization.

------------------------------------------------------------------------

# Ratings

Users can rate videos:

    ⭐ ⭐ ⭐ ⭐ ⭐

Use cases:

-   Favorite videos
-   Filter by rating
-   Create smart playlists

Example:

    Rating ≥ 4

------------------------------------------------------------------------

# Notes

Users can attach notes to videos.

Example:

    Try this recipe
    Important tutorial
    Watch later

Notes are stored in the local database.

------------------------------------------------------------------------

# Smart Playlists

Playlists are dynamic filters.

Examples:

    ⭐ Rated 5
    ⭐ Rated 4+
    📂 Collection: Memes
    🏷 Tag: Recipes
    🎬 Videos under 20 seconds

Feed becomes:

    Random shuffle inside filter

------------------------------------------------------------------------

# Selective View Mode

Default feed:

    All Videos

Selective view:

User selects a specific Photos album.

Example:

    TikTok Saves
    WhatsApp Videos
    Screen Recordings

VaultTok builds a random feed only from that album.

------------------------------------------------------------------------

# Share System

Share button opens standard iOS share sheet.

Examples:

    Send via Messages
    AirDrop
    Save again
    Copy

------------------------------------------------------------------------

# Technology Stack

## Photo Access

Framework:

    PhotoKit

Used classes:

    PHPhotoLibrary
    PHAsset
    PHFetchResult

Filtering only videos:

    PHAssetMediaType.video

------------------------------------------------------------------------

# Database

VaultTok uses **CoreData** for local storage.

Reasons:

-   Native Apple solution
-   Works well with SwiftUI
-   Object-based model
-   No external server required

Everything stored locally.

------------------------------------------------------------------------

# Data Model

## Video

    Video
    -----
    id (PHAsset identifier)
    rating
    note
    lastWatched

## Tag

    Tag
    ----
    name

## Collection

    Collection
    ----------
    name

Relationships:

    Video ↔ Tags
    Video ↔ Collections

Database stores only **metadata**.

Videos remain inside Photos library.

------------------------------------------------------------------------

# UI Layout

Main Feed:

Right side buttons:

    ❤️ Favorite
    ⭐ Rate
    📝 Note
    🏷 Tag
    📂 Collection
    📤 Share
    🎲 Random

Bottom:

    Video progress bar

------------------------------------------------------------------------

# Settings

Example settings screen:

    Auto Swipe Toggle
    Clear Watch History
    Reset Shuffle Queue
    Manage Collections

------------------------------------------------------------------------

# Privacy Philosophy

VaultTok is designed to be:

-   Offline-first
-   Private
-   No data collection
-   No servers
-   No tracking

User videos never leave the device.

------------------------------------------------------------------------

# Future Features (Optional)

Possible future improvements:

AI auto tagging Face detection Object detection Smart recommendations
iOS widgets

Example widget:

    Random Video

Tap widget → opens random video.

------------------------------------------------------------------------

# AI Agent Implementation Checklist

## Phase 1 --- Core Infrastructure

-   Setup SwiftUI project
-   Setup CoreData model
-   Implement PhotoKit access
-   Fetch video assets
-   Store identifiers

Checkpoint: App can scan videos and build local list.

------------------------------------------------------------------------

## Phase 2 --- Shuffle Engine

-   Implement shuffle queue
-   Prevent repetition
-   Implement deck-style reshuffle

Checkpoint: Feed shows randomized videos without repeats.

------------------------------------------------------------------------

## Phase 3 --- Video Feed

-   Build vertical swipe interface
-   Integrate AVPlayer
-   Implement 3-video memory buffer

Checkpoint: Smooth TikTok-style playback.

------------------------------------------------------------------------

## Phase 4 --- Metadata System

-   Implement tags
-   Implement collections
-   Implement notes
-   Implement ratings

Checkpoint: Users can organize videos.

------------------------------------------------------------------------

## Phase 5 --- Smart Filters

-   Tag search
-   Collection feeds
-   Playlist filters

Checkpoint: Filtered random feeds work.

------------------------------------------------------------------------

## Phase 6 --- UX Enhancements

-   Continue where you left off
-   Long press quick actions
-   Share integration

Checkpoint: User workflow optimized.

------------------------------------------------------------------------

## Phase 7 --- Settings

-   Auto swipe toggle
-   Reset shuffle
-   Collection management

Checkpoint: App settings functional.

------------------------------------------------------------------------

# Final Product Vision

VaultTok becomes:

    Offline TikTok
    +
    Personal Video Vault
    +
    Media Rediscovery Engine

A tool for rediscovering videos users already love.
