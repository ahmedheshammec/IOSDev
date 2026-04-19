import SwiftUI
#if canImport(ActivityKit)
import ActivityKit

/// Shared between the main app and the ByteRaptorWidget extension.
/// Add this file to BOTH targets in Xcode (main app + widget).
@available(iOS 16.2, *)
struct DownloadActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        /// 0.0 – 1.0
        var progress: Double
        var statusText: String
        var phase: Phase
        var progressDate: Date
        var progressVelocity: Double
        /// True when the app is about to suspend; widget shows a pulsing icon instead
        /// of a frozen progress bar. The pulse is driven by the system render server.
        var isIndeterminate: Bool = false

        enum Phase: String, Codable {
            case downloading
            case merging
            case saving
            case done
            case failed
        }
    }

    /// Static info that doesn't change during a download.
    var videoTitle: String
    var platform: String

    var accentColor: Color {
        switch platform.lowercased() {
        case "youtube":   return .red
        case "instagram": return Color(red: 0.83, green: 0.24, blue: 0.51)
        case "tiktok":    return .black
        case "facebook":  return Color(red: 0.06, green: 0.35, blue: 0.72)
        case "threads":   return .primary
        case "x":         return .primary
        default:          return .accentColor
        }
    }

    var systemIconName: String {
        switch platform.lowercased() {
        case "youtube":   return "play.rectangle.fill"
        case "instagram": return "camera.fill"
        case "tiktok":    return "music.note"
        case "facebook":  return "f.square.fill"
        case "threads":   return "at"
        case "x":         return "xmark"
        default:          return "arrow.down.circle.fill"
        }
    }
}
#endif
