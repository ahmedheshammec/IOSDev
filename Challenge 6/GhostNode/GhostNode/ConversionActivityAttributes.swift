import SwiftUI

#if canImport(ActivityKit)
import ActivityKit

@available(iOS 16.2, *)
struct ConversionActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var progress: Double
        var statusText: String
        var phase: Phase
        var progressDate: Date
        var progressVelocity: Double
        var isIndeterminate: Bool = false

        enum Phase: String, Codable {
            case importing
            case converting
            case saving
            case done
            case failed
        }
    }

    var filename: String

    var accentColor: Color {
        Color(red: 0.16, green: 0.48, blue: 0.95)
    }

    var systemIconName: String {
        "film.stack.fill"
    }
}
#endif
