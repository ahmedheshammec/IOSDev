
//
//  BottomBarView.swift
//  VaultTok
//
//  TikTok-style bottom navigation bar.
//  5 tabs: Home | Collections | Shuffle (center) | Tags | Settings
//

import SwiftUI

enum BottomTab: Equatable {
    case home, collections, shuffle, tags, settings
}

struct BottomBarView: View {

    @Binding var selectedTab: BottomTab
    var onReshuffle: () -> Void

    var body: some View {
        HStack(spacing: 0) {

            BottomTabItem(icon: "house.fill", label: "Home", isSelected: selectedTab == .home) {
                selectedTab = .home
            }

            BottomTabItem(icon: "folder.fill", label: "Collections", isSelected: selectedTab == .collections) {
                selectedTab = .collections
            }

            // Centre shuffle button — styled distinctively like TikTok's +
            Button(action: onReshuffle) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.98, green: 0.22, blue: 0.36),
                                         Color(red: 0.07, green: 0.88, blue: 0.84)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: 52, height: 34)
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(maxWidth: .infinity)

            BottomTabItem(icon: "tag.fill", label: "Tags", isSelected: selectedTab == .tags) {
                selectedTab = .tags
            }

            BottomTabItem(icon: "gearshape.fill", label: "Settings", isSelected: selectedTab == .settings) {
                selectedTab = .settings
            }
        }
        .frame(height: 49)
        .padding(.bottom)               // fills safe area automatically
        .background(                    // extend black below safe area
            Color.black
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

// MARK: - Tab item

struct BottomTabItem: View {

    let icon: String
    let label: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 21))
                Text(label)
                    .font(.system(size: 9, weight: .medium))
            }
            .foregroundStyle(isSelected ? .white : .white.opacity(0.45))
            .frame(maxWidth: .infinity)
        }
    }
}
