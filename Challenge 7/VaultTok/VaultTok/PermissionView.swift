
//
//  PermissionView.swift
//  VaultTok
//

import SwiftUI

struct PermissionView: View {

    @Environment(PhotoLibraryManager.self) private var photoManager

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()

                Image(systemName: "play.rectangle.on.rectangle.fill")
                    .font(.system(size: 72))
                    .foregroundStyle(.white)

                VStack(spacing: 12) {
                    Text("VaultTok")
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)

                    Text("Your personal video feed,\nbuilt from your own library.")
                        .font(.body)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.7))
                }

                Spacer()

                Button {
                    Task { await photoManager.requestPermission() }
                } label: {
                    Text("Allow Photo Access")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .padding(.horizontal, 32)

                Text("Videos stay on your device.\nNo data ever leaves.")
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.bottom, 32)
            }
            .padding()
        }
    }
}

// MARK: - Permission denied

struct PermissionDeniedView: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(.white.opacity(0.6))
                Text("Photos Access Required")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                Text("Open Settings and allow VaultTok to access your photo library.")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(.horizontal, 32)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
    }
}
