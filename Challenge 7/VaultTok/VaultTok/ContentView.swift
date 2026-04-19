
//
//  ContentView.swift
//  VaultTok
//

import SwiftUI
import Photos

struct ContentView: View {

    @Environment(PhotoLibraryManager.self) private var photoManager

    var body: some View {
        Group {
            switch photoManager.authorizationStatus {

            case .notDetermined:
                PermissionView()

            case .authorized, .limited:
                if photoManager.isLoading {
                    LoadingView()
                } else if photoManager.videoIdentifiers.isEmpty {
                    LoadingView()
                } else {
                    FeedView(identifiers: photoManager.videoIdentifiers)
                }

            case .denied, .restricted:
                PermissionDeniedView()

            @unknown default:
                PermissionDeniedView()
            }
        }
        .task {
            await photoManager.checkAndLoad()
        }
    }
}
