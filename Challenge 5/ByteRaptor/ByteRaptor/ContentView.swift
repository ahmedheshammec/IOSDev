import SwiftUI

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var path = NavigationPath()

    enum Destination: String, CaseIterable, Hashable {
        case tiktok
        case facebook
        case instagram
        case threads
        case x
        case youtube

        var title: String {
            switch self {
            case .tiktok: return "TikTok"
            case .facebook: return "Facebook"
            case .instagram: return "Instagram"
            case .threads: return "Threads"
            case .x: return "X"
            case .youtube: return "YouTube"
            }
        }

        var subtitle: String {
            switch self {
            case .tiktok: return "Download public/private posts"
            case .facebook: return "Download Facebook videos"
            case .instagram: return "Download reels and photos"
            case .threads: return "Download Threads videos and photos"
            case .x: return "Download X videos and photos"
            case .youtube: return "Pick quality before download"
            }
        }

        var imageName: String {
            switch self {
            case .tiktok: return "tik-tok"
            case .facebook: return "facebook"
            case .instagram: return "instagram"
            case .threads: return "threads"
            case .x: return "x"
            case .youtube: return "youtube"
            }
        }

        var isTemplateIcon: Bool {
            switch self {
            case .threads, .x:
                return true
            case .tiktok, .facebook, .instagram, .youtube:
                return false
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 8) {
                        Image("icon")
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(width: 64, height: 64)
                            .foregroundStyle(colorScheme == .light ? Color.black : Color.white)

                        Text("ByteRaptor")
                            .font(.largeTitle.bold())
                        Text("Select a platform to start download")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 4)

                    ForEach(Destination.allCases, id: \.self) { destination in
                        NavigationLink(value: destination) {
                            PlatformCard(
                                title: destination.title,
                                subtitle: destination.subtitle,
                                imageName: destination.imageName,
                                isTemplateIcon: destination.isTemplateIcon
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .tiktok:
                    TikTokDownloaderView()
                case .facebook:
                    FacebookDownloaderView()
                case .instagram:
                    InstagramDownloaderView()
                case .threads:
                    ThreadsDownloaderView()
                case .x:
                    XDownloaderView()
                case .youtube:
                    YouTubeDownloaderView()
                }
            }
        }
    }
}

private struct PlatformCard: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let subtitle: String
    let imageName: String
    let isTemplateIcon: Bool

    var body: some View {
        HStack(spacing: 14) {
            Group {
                if isTemplateIcon {
                    Image(imageName)
                        .resizable()
                        .renderingMode(.template)
                        .scaledToFit()
                        .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                } else {
                    Image(imageName)
                        .resizable()
                        .scaledToFit()
                }
            }
            .frame(width: 44, height: 44)
            .padding(8)
            .background(Color(.systemGray6))
            .clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(Color(.systemBackground))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(.systemGray5), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

#Preview {
    ContentView()
}
