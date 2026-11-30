import SwiftUI
import WidgetKit
import ActivityKit
import TimeezKit

@main
struct TimeezWidgets: WidgetBundle {
    var body: some Widget {
        TimerWidget()
        TimerLiveActivity()
    }
}

// MARK: - Widget écran d'accueil / écran verrouillé

struct TimerEntry: TimelineEntry {
    let date: Date
    let state: WidgetTimerState
}

struct TimerProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimerEntry {
        TimerEntry(date: .now, state: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (TimerEntry) -> Void) {
        completion(TimerEntry(date: .now, state: context.isPreview ? .sample : WidgetBridge.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimerEntry>) -> Void) {
        let state = WidgetBridge.load()
        var entries = [TimerEntry(date: .now, state: state)]
        // À la fin du compte à rebours, on affiche la phase comme terminée.
        if let end = state.countdownEnd, end > .now {
            var done = state
            done.isRunning = false
            done.countdownStart = nil
            done.countdownEnd = nil
            done.frozenTime = 0
            entries.append(TimerEntry(date: end, state: done))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct TimerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TimeezTimer", provider: TimerProvider()) { entry in
            TimerWidgetView(state: entry.state)
                .containerBackground(for: .widget) { WidgetPalette.background }
        }
        .configurationDisplayName("Timer en cours")
        .description("Le focus ou la pause en cours, en temps réel.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct TimerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let state: WidgetTimerState

    var body: some View {
        switch family {
        case .accessoryInline:
            if state.isOver {
                Text("Timeez · prêt")
            } else {
                Text("\(Image(systemName: state.symbol)) ") + TimeText(state: state).text
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: state.symbol).font(.caption2)
                    if state.isOver {
                        Text("–")
                    } else {
                        TimeText(state: state).text
                            .font(.system(.caption, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.5)
                            .multilineTextAlignment(.center)
                    }
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label(state.isOver ? "Timeez" : state.phaseTitle, systemImage: state.symbol)
                    .font(.headline)
                    .widgetAccentable()
                if state.isOver {
                    Text("Aucune session").font(.caption)
                } else {
                    TimeText(state: state).text
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                    Text(state.title).font(.caption2).lineLimit(1)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: state.symbol)
                        .foregroundStyle(WidgetPalette.accent(state.phase))
                    Spacer()
                    if !state.isOver, !state.isRunning {
                        Image(systemName: "pause.fill").font(.caption).foregroundStyle(WidgetPalette.secondary)
                    }
                }
                Spacer(minLength: 0)
                if state.isOver {
                    Text("Prêt").font(.system(.title2, design: .rounded).weight(.semibold))
                    Text("Touche pour lancer un focus").font(.caption).foregroundStyle(WidgetPalette.secondary)
                } else {
                    TimeText(state: state).text
                        .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .foregroundStyle(WidgetPalette.primary)
                    Text(state.phaseTitle)
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(WidgetPalette.accent(state.phase))
                    Text(state.title).font(.caption2).foregroundStyle(WidgetPalette.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Live Activity et Dynamic Island

struct TimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TimerActivityAttributes.self) { context in
            LockScreenActivityView(state: context.state)
                .activityBackgroundTint(WidgetPalette.background)
                .activitySystemActionForegroundColor(WidgetPalette.primary)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(state.phaseTitle, systemImage: state.symbol)
                        .font(.system(.subheadline, design: .rounded).weight(.semibold))
                        .foregroundStyle(WidgetPalette.accent(state.phase))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimeText(state: state).text
                        .font(.system(.title2, design: .rounded).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(state.title).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        if let next = state.nextTitle {
                            Text("Ensuite : \(next)").font(.caption).foregroundStyle(.secondary)
                        } else if !state.isRunning {
                            Label("En pause", systemImage: "pause.fill").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: state.symbol)
                    .foregroundStyle(WidgetPalette.accent(state.phase))
            } compactTrailing: {
                TimeText(state: state).text
                    .monospacedDigit()
                    .frame(maxWidth: 52)
                    .foregroundStyle(WidgetPalette.accent(state.phase))
            } minimal: {
                Image(systemName: state.symbol)
                    .foregroundStyle(WidgetPalette.accent(state.phase))
            }
            .keylineTint(WidgetPalette.accent(state.phase))
        }
    }
}

struct LockScreenActivityView: View {
    let state: WidgetTimerState

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: state.symbol)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(WidgetPalette.accent(state.phase), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(state.phaseTitle)
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(WidgetPalette.primary)
                Text(state.nextTitle.map { "\(state.title) · ensuite \($0)" } ?? state.title)
                    .font(.caption)
                    .foregroundStyle(WidgetPalette.secondary)
                    .lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                TimeText(state: state).text
                    .font(.system(size: 34, weight: .light, design: .rounded).monospacedDigit())
                    .foregroundStyle(WidgetPalette.primary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 140, alignment: .trailing)
                if !state.isRunning, !state.isOver {
                    Text("En pause").font(.caption2).foregroundStyle(WidgetPalette.secondary)
                }
            }
        }
        .padding(16)
    }
}

// MARK: - Commun

/// Temps affiché : compte à rebours ou chrono qui avance seul, sans mise à jour de l'app.
struct TimeText {
    let state: WidgetTimerState

    var text: Text {
        if state.isRunning, let start = state.countdownStart, let end = state.countdownEnd, end > .now {
            return Text(timerInterval: start...end, countsDown: true)
        }
        if state.isRunning, let origin = state.countUpOrigin {
            return Text(origin, style: .timer)
        }
        return Text(Self.format(state.frozenTime))
    }

    static func format(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

enum WidgetPalette {
    static let background = Color(red: 0.97, green: 0.945, blue: 0.91)
    static let primary = Color(red: 0.227, green: 0.184, blue: 0.157)
    static let secondary = Color(red: 0.54, green: 0.48, blue: 0.435)

    static func accent(_ phase: Phase) -> Color {
        switch phase {
        case .focus: Color(red: 0.85, green: 0.44, blue: 0.31)
        case .shortBreak: Color(red: 0.5, green: 0.635, blue: 0.53)
        case .longBreak: Color(red: 0.435, green: 0.573, blue: 0.659)
        case .step: Color(red: 0.753, green: 0.584, blue: 0.31)
        }
    }
}

extension WidgetTimerState {
    static let sample = WidgetTimerState(title: "Deep work", phaseTitle: "Focus", phaseRaw: "focus", symbol: "flame.fill", isRunning: true, isOver: false, countdownStart: .now, countdownEnd: .now.addingTimeInterval(25 * 60), countUpOrigin: nil, frozenTime: 25 * 60, nextTitle: nil, updatedAt: .now)
}
