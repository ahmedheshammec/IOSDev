import ActivityKit
import SwiftUI
import WidgetKit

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

struct GhostNodeConversionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ConversionActivityAttributes.self) { context in
            LockScreenConversionView(context: context)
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
                    Text("MP4")
                        .font(.caption2.weight(.semibold))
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

private func interpolatedProgress(_ state: ConversionActivityAttributes.ContentState, at date: Date) -> Double {
    guard state.phase == .converting, state.progressVelocity > 0 else {
        return state.progress
    }
    let elapsed = max(date.timeIntervalSince(state.progressDate), 0)
    return min(state.progress + state.progressVelocity * elapsed, 0.99)
}

private struct LiveProgressRing: View {
    let state: ConversionActivityAttributes.ContentState
    let color: Color
    var lineWidth: CGFloat = 3
    var size: CGFloat = 22

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            let p = interpolatedProgress(state, at: timeline.date)
            ZStack {
                Circle()
                    .stroke(color.opacity(0.22), lineWidth: lineWidth)
                Circle()
                    .trim(from: 0, to: max(p, 0.001))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.25), value: p)
            }
            .frame(width: size, height: size)
        }
    }
}

private struct LockScreenConversionView: View {
    let context: ActivityViewContext<ConversionActivityAttributes>

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(context.attributes.accentColor.opacity(0.10))
                    .frame(width: 58, height: 58)

                TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
                    let p = interpolatedProgress(context.state, at: timeline.date)
                    ZStack {
                        Circle()
                            .stroke(context.attributes.accentColor.opacity(0.22), lineWidth: 4)
                        Circle()
                            .trim(from: 0, to: max(p, 0.001))
                            .stroke(progressTint(context), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeInOut(duration: 0.25), value: p)
                    }
                    .frame(width: 52, height: 52)
                }

                activityIcon(context)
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

private struct IslandLeadingView: View {
    let context: ActivityViewContext<ConversionActivityAttributes>

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(context.attributes.accentColor.opacity(0.12))
                .frame(width: 42, height: 42)
            activityIcon(context)
        }
    }
}

private struct IslandTrailingView: View {
    let context: ActivityViewContext<ConversionActivityAttributes>

    var body: some View {
        HStack(spacing: 8) {
            Text(phaseLabel(context.state.phase))
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            LiveProgressRing(
                state: context.state,
                color: progressTint(context),
                lineWidth: 3.5,
                size: 32
            )
        }
    }
}

private struct IslandBottomView: View {
    let context: ActivityViewContext<ConversionActivityAttributes>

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

private struct MinimalView: View {
    let context: ActivityViewContext<ConversionActivityAttributes>

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let p = interpolatedProgress(context.state, at: timeline.date)
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(p, 0.001))
                    .stroke(progressTint(context), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 14, height: 14)
        }
    }
}

@ViewBuilder
private func activityIcon(_ context: ActivityViewContext<ConversionActivityAttributes>) -> some View {
    let symbol = context.state.phase == .done ? "checkmark" : context.state.phase == .failed ? "exclamationmark" : context.attributes.systemIconName
    if #available(iOS 17, *), context.state.isIndeterminate {
        Image(systemName: symbol)
            .font(.title3.weight(.semibold))
            .foregroundStyle(progressTint(context))
            .symbolEffect(.pulse)
    } else {
        Image(systemName: symbol)
            .font(.title3.weight(.semibold))
            .foregroundStyle(progressTint(context))
    }
}

private func displayTitle(_ context: ActivityViewContext<ConversionActivityAttributes>) -> String {
    context.attributes.filename.isEmpty ? "MP4 Conversion" : context.attributes.filename
}

private func phaseLabel(_ phase: ConversionActivityAttributes.ContentState.Phase) -> String {
    switch phase {
    case .importing: return "preparing"
    case .converting: return "converting"
    case .saving: return "saving"
    case .done: return "done"
    case .failed: return "failed"
    }
}

private func progressTint(_ context: ActivityViewContext<ConversionActivityAttributes>) -> Color {
    switch context.state.phase {
    case .done: return .green
    case .failed: return .red
    default: return context.attributes.accentColor
    }
}
