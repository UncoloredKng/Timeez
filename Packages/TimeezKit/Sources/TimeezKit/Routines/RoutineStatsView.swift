import SwiftUI
import SwiftData

/// Suivi d'une routine : série, taux de complétion sur 30 jours, écart moyen par étape.
struct RoutineStatsSummary: View {
    let routine: RoutineRecord
    @Query private var sessions: [SessionRecord]

    init(routine: RoutineRecord) {
        self.routine = routine
        let id: UUID? = routine.id
        _sessions = Query(filter: #Predicate<SessionRecord> { $0.routineID == id }, sort: \SessionRecord.startedAt, order: .reverse)
    }

    var body: some View {
        let runs = sessions.map(\.routineRun)
        if runs.isEmpty {
            Text("Lance la routine une première fois pour voir ton suivi.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        } else {
            let streak = RoutineAnalytics.streak(runs, schedule: routine.schedule)
            let rate = RoutineAnalytics.completionRate(runs, schedule: routine.schedule)
            HStack(spacing: 10) {
                StatTile(value: "\(streak)", label: streak > 1 ? "jours de suite" : "jour de suite", color: Theme.step)
                StatTile(value: "\(Int((rate * 100).rounded())) %", label: "sur 30 jours", color: Theme.success)
                StatTile(value: "\(runs.count)", label: runs.count > 1 ? "exécutions" : "exécution")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            let deviations = RoutineAnalytics.averageDeviation(runs)
            ForEach(routine.steps) { step in
                if let deviation = deviations[step.id] {
                    HStack {
                        Image(systemName: step.symbol).foregroundStyle(Theme.step).frame(width: 24)
                        Text(step.name.isEmpty ? step.kind.title : step.name)
                        Spacer()
                        Text(deviationText(deviation))
                            .font(.system(.subheadline, design: .rounded).monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }

    private func deviationText(_ deviation: TimeInterval) -> String {
        let minutes = Int((abs(deviation) / 60).rounded())
        if minutes == 0 { return String(localized: "dans les temps") }
        return deviation > 0 ? String(localized: "+\(minutes) min en moyenne") : String(localized: "−\(minutes) min en moyenne")
    }
}

/// Résumé de fin de routine : durée réelle vs prévue, étapes faites / passées.
struct RoutineSummaryView: View {
    var snapshot: TimerSnapshot
    @Query private var sessions: [SessionRecord]

    init(snapshot: TimerSnapshot) {
        self.snapshot = snapshot
        let id = snapshot.sessionID
        _sessions = Query(filter: #Predicate<SessionRecord> { $0.id == id })
    }

    var body: some View {
        let planned = snapshot.routineItems.reduce(0) { $0 + $1.estimate }
        let session = sessions.first
        let real = session.map { ($0.endedAt ?? snapshot.updatedAt).timeIntervalSince($0.startedAt) }
            ?? snapshot.sessionStartedAt.map { snapshot.updatedAt.timeIntervalSince($0) } ?? 0
        let run = session?.routineRun
        let stepCount = Set(snapshot.routineItems.map(\.stepID)).count
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                StatTile(value: formatMinutes(real), label: "réel")
                StatTile(value: formatMinutes(planned), label: "prévu")
            }
            HStack(spacing: 10) {
                StatTile(value: "\(run?.doneCount ?? 0)/\(stepCount)", label: "étapes faites", color: Theme.success)
                StatTile(value: "\(run?.skippedCount ?? 0)", label: "passées")
            }
            Text(deltaText(planned - real))
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(planned - real >= 0 ? Theme.success : Theme.textSecondary)
        }
    }
}
