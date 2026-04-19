import SwiftUI

struct ContentView: View {
    @Environment(\.colorScheme) private var colorScheme

    enum Destination: String, CaseIterable, Hashable {
        case passwordGenie
        case imageToLink
        case quickLink
        case videoNameGen
        case convertToMP4
        case mediumNode
        case shortURL

        var title: String {
            switch self {
            case .passwordGenie: return "Password Genie Node"
            case .imageToLink: return "IMG to Link Node"
            case .quickLink: return "Quick Link Node"
            case .videoNameGen: return "Video Name Gen Node"
            case .convertToMP4: return "Convert to MP4 Node"
            case .mediumNode: return "Medium Node"
            case .shortURL: return "Short URL Node"
            }
        }

        var subtitle: String {
            switch self {
            case .passwordGenie: return "Generate strong share-ready passwords"
            case .imageToLink: return "Upload image from Photos/Files"
            case .quickLink: return "Upload any file and copy its link"
            case .videoNameGen: return "Generate timestamped video names"
            case .convertToMP4: return "Convert video files and save to Photos"
            case .mediumNode: return "Read & archive Medium articles offline"
            case .shortURL: return "Paste a long URL and get a short link"
            }
        }

        var symbolName: String {
            switch self {
            case .passwordGenie: return "key.fill"
            case .imageToLink: return "photo.badge.arrow.down"
            case .quickLink: return "paperclip"
            case .videoNameGen: return "video.badge.plus"
            case .convertToMP4: return "film.stack.fill"
            case .mediumNode: return "books.vertical.fill"
            case .shortURL: return "link.badge.plus"
            }
        }
    }

    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Image("icon6")
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)

                        Text("GhostNode")
                            .font(.largeTitle.bold())
                        Text("Select a node to continue")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 12)

                    ForEach(Destination.allCases, id: \.self) { destination in
                        NavigationLink(value: destination) {
                            NodeCard(
                                title: destination.title,
                                subtitle: destination.subtitle,
                                symbolName: destination.symbolName
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .scrollIndicators(.visible)
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .passwordGenie:
                    PasswordGenieView()
                case .imageToLink:
                    ImageToLinkView()
                case .quickLink:
                    QuickLinkView()
                case .videoNameGen:
                    VideoNameGenView()
                case .convertToMP4:
                    ConvertToMP4View()
                case .mediumNode:
                    MediumNodeView()
                case .shortURL:
                    ShortURLView()
                }
            }
        }
    }
}

private struct NodeCard: View {
    let title: String
    let subtitle: String
    let symbolName: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbolName)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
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
