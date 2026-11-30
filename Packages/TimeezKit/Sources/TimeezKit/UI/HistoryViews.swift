import SwiftUI
import SwiftData

/// Liste des sessions passées, regroupées par jour.
struct HistoryList: View {
    @Query private var sessions: [SessionRecord]
    var limit: Int?

    /// Sessions d'un intervalle (ou toutes).
    init(interval: DateInterval? = nil, limit: Int? = nil) {
        self.limit = limit
        if let interval {
            let start = interval.start, end = interval.end
            _sessions = Query(filter: #Predicate<SessionRecord> { $0.startedAt >= start && $0.startedAt < end }, sort: \SessionRecord.startedAt, order: .reverse)
        } else {
            _sessions = Query(sort: \SessionRecord.startedAt, order: .reverse)
        }
    }

    var body: some View {
        let shown = limit.map { Array(sessions.prefix($0)) } ?? sessions
        if shown.isEmpty {
            Text("Tes sessions apparaîtront ici.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        ForEach(groupByDay(shown), id: \.day) { group in
            Section(group.day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                ForEach(group.sessions) { session in
                    NavigationLink {
                        SessionDetailView(session: session)
                    } label: {
                        SessionRow(session: session)
                    }
                }
            }
        }
    }

    private func groupByDay(_ sessions: [SessionRecord]) -> [(day: Date, sessions: [SessionRecord])] {
        let calendar = Calendar.current
        let groups = Dictionary(grouping: sessions) { calendar.startOfDay(for: $0.startedAt) }
        return groups.keys.sorted(by: >).map { ($0, groups[$0] ?? []) }
    }
}

struct SessionRow: View {
    var session: SessionRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title.isEmpty ? session.mode.titleString : session.title)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(formatMinutes(session.mode == .routine ? totalDuration : session.focusDuration))
                .font(.system(.subheadline, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var totalDuration: TimeInterval { (session.segments ?? []).reduce(0) { $0 + $1.duration } }

    private var symbol: String {
        switch session.mode {
        case .pomodoro: "timer"
        case .flowmodoro: "water.waves"
        case .routine: "list.bullet"
        }
    }

    private var color: Color {
        switch session.mode {
        case .pomodoro: Theme.focus
        case .flowmodoro: Theme.longBreak
        case .routine: Theme.step
        }
    }

    private var subtitle: String {
        var parts = [session.startedAt.formatted(date: .omitted, time: .shortened)]
        if let tag = session.tag { parts.append(tag.title) }
        if !session.intention.isEmpty { parts.append(session.intention) }
        return parts.joined(separator: " · ")
    }
}

/// Détail d'une session : intention et étiquette modifiables, segments.
struct SessionDetailView: View {
    @Bindable var session: SessionRecord
    @Environment(\.modelContext) private var context

    var body: some View {
        Form {
            Section {
                TextField("Intention", text: $session.intention, prompt: Text("Ajouter une intention"))
                Picker("Étiquette", selection: Binding(get: { session.tag }, set: { session.tag = $0 })) {
                    Text("Aucune").tag(SessionTag?.none)
                    ForEach(SessionTag.allCases) { Label($0.title, systemImage: $0.symbol).tag(SessionTag?.some($0)) }
                }
            } footer: {
                Text("Modifier un template ne change pas l'historique : chaque session garde ses réglages d'origine.")
            }
            Section {
                LabeledContent("Début", value: session.startedAt.formatted(date: .abbreviated, time: .shortened))
                if let end = session.endedAt {
                    LabeledContent("Fin", value: end.formatted(date: .omitted, time: .shortened))
                }
                LabeledContent("Focus", value: formatMinutes(session.focusDuration))
                LabeledContent("Pauses", value: formatMinutes(session.breakDuration))
                if session.unconfirmedSeconds > 0 {
                    LabeledContent("Non confirmé", value: formatMinutes(session.unconfirmedSeconds))
                }
                if let config = session.config, config.mode != .routine {
                    LabeledContent("Réglages", value: TemplateRecord.summary(mode: config.mode, pomodoro: config.pomodoro, flowmodoro: config.flowmodoro))
                }
            }
            Section("Segments") {
                ForEach(session.sortedSegments) { segment in
                    HStack {
                        Circle().fill(Theme.accent(for: segment.phase)).frame(width: 8, height: 8)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(segmentTitle(segment))
                                .font(.system(.subheadline, design: .rounded))
                            Text("\(segment.startedAt.formatted(date: .omitted, time: .shortened)) – \(segment.endedAt.formatted(date: .omitted, time: .shortened))")
                                .font(.caption2)
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        if segment.skipped {
                            Text("sautée").font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Text(formatMinutes(segment.duration))
                            .font(.system(.subheadline, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
        .navigationTitle(session.title.isEmpty ? session.mode.titleString : session.title)
        #if os(macOS)
        .formStyle(.grouped)
        #endif
        .onDisappear { try? context.save() }
    }

    private func segmentTitle(_ segment: SegmentRecord) -> String {
        if !segment.title.isEmpty { return segment.title }
        switch segment.phase {
        case .focus: return String(localized: "Focus")
        case .shortBreak: return String(localized: "Pause courte")
        case .longBreak: return String(localized: "Pause longue")
        case .step: return String(localized: "Étape")
        }
    }
}

extension TimerMode {
    var titleString: String {
        switch self {
        case .pomodoro: String(localized: "Pomodoro")
        case .flowmodoro: String(localized: "Flowmodoro")
        case .routine: String(localized: "Routine")
        }
    }
}

