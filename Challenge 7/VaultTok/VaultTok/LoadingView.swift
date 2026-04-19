
//
//  LoadingView.swift
//  VaultTok
//

import SwiftUI

struct LoadingView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.5)
                VStack(spacing: 6) {
                    Text("Loading your feed...")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Scanning your videos")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }
}
