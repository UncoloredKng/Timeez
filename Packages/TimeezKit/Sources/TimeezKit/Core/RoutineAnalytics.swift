import Foundation

/// Résultat d'une étape lors d'une exécution de routine.
public struct RoutineStepResult: Equatable, Sendable {
    public var stepID: UUID
    public var duration: TimeInterval
    public var planned: TimeInterval?
    public var skipped: Bool

    public init(stepID: UUID, duration: TimeInterval, planned: TimeInterval?, skipped: Bool) {
        self.stepID = stepID
        self.duration = duration
        self.planned = planned
        self.skipped = skipped
    }
}

/// Une exécution de routine (une session).
public struct RoutineRun: Equatable, Sendable {
    public var startedAt: Date
    public var endedAt: Date?
    /// Allée jusqu'au bout (pas arrêtée en route).
    public var completed: Bool
    public var steps: [RoutineStepResult]

    public init(startedAt: Date, endedAt: Date?, completed: Bool, steps: [RoutineStepResult]) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.completed = completed
        self.steps = steps
    }

    public var doneCount: Int { Set(steps.filter { !$0.skipped }.map(\.stepID)).count }
    public var skippedCount: Int {
        let done = Set(steps.filter { !$0.skipped }.map(\.stepID))
        return Set(steps.filter { $0.skipped && !done.contains($0.stepID) }.map(\.stepID)).count
    }
}

/// Suivi des routines : série, taux de complétion, écart moyen par étape. Fonctions pures.
public enum RoutineAnalytics {

    /// Nombre de jours consécutifs avec une exécution complète, jusqu'à aujourd'hui
    /// (ou hier, si la routine n'a pas encore été faite aujourd'hui).
    /// Avec une planification, les jours non planifiés ne cassent pas la série.
    public static func streak(_ runs: [RoutineRun], schedule: RoutineSchedule? = nil, now: Date = .now, calendar: Calendar = .current) -> Int {
        let doneDays = Set(runs.filter(\.completed).map { calendar.startOfDay(for: $0.startedAt) })
        var day = calendar.startOfDay(for: now)
        if !doneDays.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        for _ in 0..<3650 {
            let planned = schedule.map { $0.weekdays.isEmpty || $0.weekdays.contains(calendar.component(.weekday, from: day)) } ?? true
            if doneDays.contains(day) {
                count += 1
            } else if planned {
                break
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// Taux de complétion sur les `days` derniers jours : jours réussis / jours prévus.
    /// Sans planification, chaque jour compte comme prévu.
    public static func completionRate(_ runs: [RoutineRun], schedule: RoutineSchedule? = nil, days: Int = 30, now: Date = .now, calendar: Calendar = .current) -> Double {
        let today = calendar.startOfDay(for: now)
        guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) else { return 0 }
        let doneDays = Set(runs.filter(\.completed).map { calendar.startOfDay(for: $0.startedAt) }.filter { $0 >= start && $0 <= today })
        var planned = 0
        var day = start
        while day <= today {
            let weekday = calendar.component(.weekday, from: day)
            if schedule.map({ $0.weekdays.isEmpty || $0.weekdays.contains(weekday) }) ?? true || doneDays.contains(day) {
                planned += 1
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return planned == 0 ? 0 : Double(doneDays.count) / Double(planned)
    }

    /// Écart moyen (réel − prévu) par étape, sur les étapes faites avec une durée prévue.
    /// Positif = plus long que prévu.
    public static func averageDeviation(_ runs: [RoutineRun]) -> [UUID: TimeInterval] {
        var sums: [UUID: (total: TimeInterval, count: Int)] = [:]
        for run in runs {
            // Un bloc de focus peut compter plusieurs segments : on les cumule par étape et par exécution.
            var perStep: [UUID: (duration: TimeInterval, planned: TimeInterval)] = [:]
            for step in run.steps where !step.skipped {
                guard let planned = step.planned else { continue }
                perStep[step.stepID, default: (0, 0)].duration += step.duration
                perStep[step.stepID, default: (0, 0)].planned += planned
            }
            for (id, value) in perStep {
                sums[id, default: (0, 0)].total += value.duration - value.planned
                sums[id, default: (0, 0)].count += 1
            }
        }
        return sums.mapValues { $0.total / Double($0.count) }
    }
}
