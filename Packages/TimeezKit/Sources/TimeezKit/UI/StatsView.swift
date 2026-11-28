import SwiftUI
import SwiftData
import Charts

#if !os(watchOS)

/// Onglet Bilan : jour / semaine / mois, focus et pauses, objectif, étiquettes, plages horaires, historique.
public struct StatsView: View {
    var store: TimerStore
    @State private var period: StatsPeriod = .day
    @State private var anchor = Date()

    public init(store: TimerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            let interval = period.interval(containing: anchor)
            List {
                Section {
                    Picker("Période", selection: $period) {
                        ForEach(StatsPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Button { anchor = period.shifted(anchor, by: -1) } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.plain)
                        Spacer()
                        Text(title(for: interval))
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Button { anchor = period.shifted(anchor, by: 1) } label: { Image(systemName: "chevron.right") }
                            .buttonStyle(.plain)
                            .disabled(interval.end > .now)
                            .opacity(interval.end > .now ? 0.3 : 1)
                    }
                    .foregroundStyle(Theme.focus)
                }
                .listRowBackground(Color.clear)

                PeriodStats(interval: interval, period: period, preferences: store.preferences)

                RoutinesTrackingSection()

                Section("Sessions") {
                    HistoryList(interval: interval)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Bilan")
            .onChange(of: period) { anchor = .now }
        }
        .tint(Theme.focus)
    }

    private func title(for interval: DateInterval) -> String {
        let calendar = Calendar.current
        switch period {
        case .day:
            if calendar.isDateInToday(interval.start) { return String(localized: "Aujourd'hui") }
            if calendar.isDateInYesterday(interval.start) { return String(localized: "Hier") }
            return interval.start.formatted(.dateTime.weekday(.wide).day().month())
        case .week:
            let last = interval.end.addingTimeInterval(-1)
            return "\(interval.start.formatted(.dateTime.day().month(.abbreviated))) – \(last.formatted(.dateTime.day().month(.abbreviated)))"
        case .month:
            return interval.start.formatted(.dateTime.month(.wide).year())
        }
    }
}

/// Chiffres et graphiques d'une période.
struct PeriodStats: View {
    let interval: DateInterval
    let period: StatsPeriod
    let preferences: Preferences
    @Query private var segments: [SegmentRecord]

    init(interval: DateInterval, period: StatsPeriod, preferences: Preferences) {
        self.interval = interval
        self.period = period
        self.preferences = preferences
        let start = interval.start, end = interval.end
        _segments = Query(filter: #Predicate<SegmentRecord> { $0.endedAt > start && $0.startedAt < end })
    }

    var body: some View {
        let summary = StatsEngine.summarize(segments.map(\.statSegment), in: interval)
        let goal = preferences.dailyGoalMinutes * 60

        Section {
            HStack(spacing: 10) {
                StatTile(value: formatMinutes(summary.focus), label: "de focus", color: Theme.focus)
                StatTile(value: formatMinutes(summary.breaks), label: "de pause", color: Theme.shortBreak)
            }
            HStack(spacing: 10) {
                StatTile(value: summary.focus > 0 ? "\(Int((summary.breakRatio * 60).rounded())) min" : "–", label: "de pause par heure de focus")
                StatTile(value: "\(summary.skippedBreaks)", label: summary.skippedBreaks > 1 ? "pauses sautées" : "pause sautée")
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)

        Section {
            switch period {
            case .day:
                GoalProgress(focus: summary.focus, preferences: preferences)
            case .week, .month:
                let days = summary.daysReachingGoal(goal)
                Text(days == 0
                     ? String(localized: "Objectif de \(formatMinutes(goal)) par jour : chaque petit pas compte.")
                     : String(localized: "Objectif atteint \(days) jour(s) sur la période. Bien joué !"))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
        } header: {
            Text("Objectif")
        }

        if summary.focus > 0 {
            Section(period == .day ? "Focus par heure" : "Focus par jour") {
                if period == .day {
                    HourChart(summary: summary)
                } else {
                    DayChart(summary: summary, interval: interval, goal: goal)
                }
            }
            Section("Par étiquette") {
                TagChart(summary: summary)
            }
            if period != .day {
                Section("Plages horaires") {
                    HourChart(summary: summary)
                }
            }
        }
    }
}

/// Progression vers l'objectif du jour et rappel du plafond.
struct GoalProgress: View {
    var focus: TimeInterval
    var preferences: Preferences

    var body: some View {
        let status = DailyGoalStatus.evaluate(focus: focus, goalMinutes: preferences.dailyGoalMinutes, capMinutes: preferences.dailyCapMinutes)
        let goal = preferences.dailyGoalMinutes * 60
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(formatMinutes(focus)) sur \(formatMinutes(goal))")
                    .font(.system(.subheadline, design: .rounded).weight(.medium))
                Spacer()
                if let cap = preferences.dailyCapMinutes {
                    Text("plafond \(formatMinutes(cap * 60))")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            ProgressView(value: min(1, focus / max(1, goal)))
                .tint(focus < goal ? Theme.focus : Theme.success)
            Text(status.message ?? String(localized: "Avance à ton rythme, chaque focus compte."))
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.vertical, 4)
    }
}

struct HourChart: View {
    var summary: StatsSummary

    var body: some View {
        let hours = summary.focusByHour.keys.sorted()
        let first = min(hours.first ?? 8, 8), last = max(hours.last ?? 18, 18)
        Chart {
            ForEach(Array(first...last), id: \.self) { hour in
                BarMark(x: .value("Heure", hour), y: .value("Minutes", (summary.focusByHour[hour] ?? 0) / 60))
                    .foregroundStyle(Theme.focus.gradient)
                    .cornerRadius(3)
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: 3)) { value in
                AxisValueLabel { if let h = value.as(Int.self) { Text("\(h) h") } }
            }
        }
        .chartYAxisLabel("min")
        .frame(height: 160)
        .padding(.vertical, 6)
    }
}

struct DayChart: View {
    var summary: StatsSummary
    var interval: DateInterval
    var goal: TimeInterval

    var body: some View {
        let days = dayList()
        Chart {
            ForEach(days, id: \.self) { day in
                BarMark(x: .value("Jour", day, unit: .day), y: .value("Heures", (summary.focusByDay[day] ?? 0) / 3600))
                    .foregroundStyle((summary.focusByDay[day] ?? 0) >= goal ? Theme.success.gradient : Theme.focus.gradient)
                    .cornerRadius(3)
            }
            RuleMark(y: .value("Objectif", goal / 3600))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Theme.textSecondary)
                .annotation(position: .top, alignment: .leading) {
                    Text("objectif").font(.caption2).foregroundStyle(Theme.textSecondary)
                }
        }
        .chartYAxisLabel("h")
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: days.count > 10 ? 7 : 1)) { _ in
                AxisValueLabel(format: days.count > 10 ? .dateTime.day() : .dateTime.weekday(.narrow))
            }
        }
        .frame(height: 170)
        .padding(.vertical, 6)
    }

    private func dayList() -> [Date] {
        var result: [Date] = []
        var day = interval.start
        let calendar = Calendar.current
        while day < interval.end {
            result.append(calendar.startOfDay(for: day))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return result
    }
}

struct TagChart: View {
    var summary: StatsSummary

    var body: some View {
        let entries = summary.focusByTag
            .map { (name: $0.key?.title ?? String(localized: "Sans étiquette"), value: $0.value) }
            .sorted { $0.value > $1.value }
        Chart(entries, id: \.name) { entry in
            BarMark(x: .value("Minutes", entry.value / 60), y: .value("Étiquette", entry.name))
                .foregroundStyle(Theme.focus.opacity(0.85))
                .cornerRadius(3)
                .annotation(position: .trailing) {
                    Text(formatMinutes(entry.value)).font(.caption2).foregroundStyle(Theme.textSecondary)
                }
        }
        .chartXAxis(.hidden)
        .frame(height: CGFloat(max(1, entries.count)) * 34 + 10)
        .padding(.vertical, 6)
    }
}

/// Suivi rapide des routines (série et complétion sur 30 jours).
struct RoutinesTrackingSection: View {
    @Query(sort: \RoutineRecord.sortIndex) private var routines: [RoutineRecord]

    var body: some View {
        if !routines.isEmpty {
            Section("Routines") {
                ForEach(routines) { routine in
                    NavigationLink {
                        Form {
                            Section { RoutineStatsSummary(routine: routine) }
                        }
                        .navigationTitle(routine.name)
                    } label: {
                        Label(routine.name, systemImage: routine.symbol)
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
            }
        }
    }
}
#endif
