import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - Attributes (must match the definition in the main app 1-for-1)

struct DownloadActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var progress: Double
        var statusText: String
        var phase: Phase
        var progressDate: Date
        /// Rate of change of progress per second (e.g. 0.01 = 1 %/sec), capped at 0.01.
        var progressVelocity: Double
        /// True when the app is about to suspend; widget shows a pulsing icon.
        var isIndeterminate: Bool = false

        enum Phase: String, Codable {
            case downloading, merging, saving, done, failed
        }
    }

    var videoTitle: String
    var platform: String

    var accentColor: Color {
        switch platform.lowercased() {
        case "youtube":   return .red
        case "instagram": return Color(red: 0.83, green: 0.24, blue: 0.51)
        case "tiktok":    return .black
        case "facebook":  return Color(red: 0.06, green: 0.35, blue: 0.72)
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

// MARK: - Widget

struct ByteRaptorWidgetLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DownloadActivityAttributes.self) { context in
            LockScreenView(context: context)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandLeadingView(context: context)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTrailingView(context: context)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandBottomView(context: context)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: context.attributes.systemIconName)
                        .foregroundStyle(context.attributes.accentColor)
                        .font(.caption2.weight(.bold))
                    Text("Raptor")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }
                .padding(.leading, 2)
            } compactTrailing: {
                LiveProgressRing(
                    state: context.state,
                    color: context.attributes.accentColor,
                    lineWidth: 2.2,
                    size: 16
                )
                .padding(.trailing, 2)
            } minimal: {
                MinimalView(context: context)
            }
            .keylineTint(context.attributes.accentColor)
            .contentMargins(.horizontal, 14, for: .expanded)
            .contentMargins(.bottom, 10, for: .expanded)
        }
    }
}

// MARK: - Velocity-based extrapolation
// progressDate is the timestamp of the last real update from the app.
// progressVelocity is the download rate in progress-units/sec (capped at 0.01).
// The widget renders at animation frame rate; tl.date advances with real time,
// so elapsed grows and extrapolated progress moves forward smoothly — even after
// the main app is suspended.

private func interpolatedProgress(_ state: DownloadActivityAttributes.ContentState, at date: Date) -> Double {
    guard state.phase == .downloading, state.progressVelocity > 0 else {
        return state.progress
    }
    let elapsed = max(date.timeIntervalSince(state.progressDate), 0)
    return min(state.progress + state.progressVelocity * elapsed, 0.99)
}

// MARK: - AirDrop-style filling ring

private struct LiveProgressRing: View {
    let state: DownloadActivityAttributes.ContentState
    let color: Color
    var lineWidth: CGFloat = 3
    var size: CGFloat = 22

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { tl in
            let p = interpolatedProgress(state, at: tl.date)
            ZStack {
                Circle()
                    .stroke(color.opacity(0.22), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(p, 0.001))
                    .stroke(color,
                            style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.25), value: p)
            }
            .frame(width: size, height: size)
        }
    }
}

// MARK: - Lock Screen / Banner

private struct LockScreenView: View {
    let context: ActivityViewContext<DownloadActivityAttributes>

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(context.attributes.accentColor.opacity(0.10))
                    .frame(width: 58, height: 58)

                TimelineView(.periodic(from: .now, by: 0.25)) { tl in
                    let p = interpolatedProgress(context.state, at: tl.date)
                    ZStack {
                        Circle()
                            .stroke(context.attributes.accentColor.opacity(0.22), lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: max(p, 0.001))
                            .stroke(progressTint(context),
                                    style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.25), value: p)
                    }
                    .frame(width: 52, height: 52)
                }

                if #available(iOS 17, *), context.state.isIndeterminate {
                    Image(systemName: context.attributes.systemIconName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(context.attributes.accentColor)
                        .symbolEffect(.pulse)
                } else {
                    Image(systemName: context.attributes.systemIconName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(context.attributes.accentColor)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(displayTitle(context))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(context.state.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.regularMaterial)
    }
}

// MARK: - Dynamic Island Expanded

private struct IslandLeadingView: View {
    let context: ActivityViewContext<DownloadActivityAttributes>

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(context.attributes.accentColor.opacity(0.12))
                .frame(width: 42, height: 42)
            if #available(iOS 17, *), context.state.isIndeterminate {
                Image(systemName: context.attributes.systemIconName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(context.attributes.accentColor)
                    .symbolEffect(.pulse)
            } else {
                Image(systemName: context.attributes.systemIconName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(context.attributes.accentColor)
            }
        }
    }
}

private struct IslandTrailingView: View {
    let context: ActivityViewContext<DownloadActivityAttributes>

    var body: some View {
        HStack(spacing: 8) {
            Text(phaseLabel(context.state.phase))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            LiveProgressRing(
                state: context.state,
                color: context.attributes.accentColor,
                lineWidth: 3.5,
                size: 32
            )
        }
    }

    private func phaseLabel(_ phase: DownloadActivityAttributes.ContentState.Phase) -> String {
        switch phase {
        case .downloading: return "downloading"
        case .merging:     return "merging"
        case .saving:      return "saving"
        case .done:        return "done ✓"
        case .failed:      return "failed"
        }
    }
}

private struct IslandBottomView: View {
    let context: ActivityViewContext<DownloadActivityAttributes>

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(displayTitle(context))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(context.state.statusText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

// MARK: - Minimal

private struct MinimalView: View {
    let context: ActivityViewContext<DownloadActivityAttributes>

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let p = interpolatedProgress(context.state, at: tl.date)
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(context.attributes.accentColor,
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
        }
    }
}

// MARK: - Helpers

private func displayTitle(_ context: ActivityViewContext<DownloadActivityAttributes>) -> String {
    context.attributes.videoTitle.isEmpty
        ? "\(context.attributes.platform) Download"
        : context.attributes.videoTitle
}

private func progressTint(_ context: ActivityViewContext<DownloadActivityAttributes>) -> Color {
    switch context.state.phase {
    case .done:   return .green
    case .failed: return .red
    default:      return context.attributes.accentColor
    }
}
