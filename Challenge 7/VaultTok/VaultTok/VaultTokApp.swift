
//
//  VaultTokApp.swift
//  VaultTok
//

import SwiftUI

@main
struct VaultTokApp: App {

    // @Observable objects are passed via .environment(), not .environmentObject()
    private var photoManager = PhotoLibraryManager.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(photoManager)
                .preferredColorScheme(.dark)
        }
    }
}
