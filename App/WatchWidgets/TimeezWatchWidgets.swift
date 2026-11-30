import SwiftUI
import WidgetKit
import TimeezKit

/// Widget Smart Stack et complications de la montre : le timer en cours, en temps réel.
@main
struct TimeezWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TimeezWatchTimer", provider: WatchTimerProvider()) { entry in
            WatchTimerWidgetView(state: entry.state)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Timer en cours")
        .description("Le focus, la pause ou l'étape en cours.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .accessoryCorner])
    }
}

struct WatchTimerEntry: TimelineEntry {
    let date: Date
    let state: WidgetTimerState
}

struct WatchTimerProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchTimerEntry {
        WatchTimerEntry(date: .now, state: .watchSample)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchTimerEntry) -> Void) {
        completion(WatchTimerEntry(date: .now, state: context.isPreview ? .watchSample : WidgetBridge.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchTimerEntry>) -> Void) {
        let state = WidgetBridge.load()
        var entries = [WatchTimerEntry(date: .now, state: state)]
        if let end = state.countdownEnd, end > .now {
            var done = state
            done.isRunning = false
            done.countdownStart = nil
            done.countdownEnd = nil
            done.frozenTime = 0
            entries.append(WatchTimerEntry(date: end, state: done))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct WatchTimerWidgetView: View {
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
                        .foregroundStyle(WidgetPalette.accent(state.phase))
                    if state.isOver {
                        Text("–")
                    } else {
                        TimeText(state: state).text
                            .font(.system(.caption2, design: .rounded).monospacedDigit())
                            .minimumScaleFactor(0.5)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(2)
            }
        case .accessoryCorner:
            Image(systemName: state.symbol)
                .font(.title3)
                .foregroundStyle(WidgetPalette.accent(state.phase))
                .widgetLabel {
                    if state.isOver { Text("Timeez") } else { TimeText(state: state).text }
                }
        default:
            VStack(alignment: .leading, spacing: 1) {
                Label(state.isOver ? "Timeez" : state.phaseTitle, systemImage: state.symbol)
                    .font(.headline)
                    .foregroundStyle(WidgetPalette.accent(state.phase))
                    .widgetAccentable()
                if state.isOver {
                    Text("Aucune session").font(.caption)
                } else {
                    TimeText(state: state).text
                        .font(.system(.title3, design: .rounded).monospacedDigit())
                    Text(state.isRunning ? state.title : "En pause · \(state.title)")
                        .font(.caption2)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension WidgetTimerState {
    static let watchSample = WidgetTimerState(title: "Deep work", phaseTitle: "Focus", phaseRaw: "focus", symbol: "flame.fill", isRunning: true, isOver: false, countdownStart: .now, countdownEnd: .now.addingTimeInterval(25 * 60), countUpOrigin: nil, frozenTime: 25 * 60, nextTitle: nil, updatedAt: .now)
}
