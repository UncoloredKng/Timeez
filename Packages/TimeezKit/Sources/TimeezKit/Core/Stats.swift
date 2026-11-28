import Foundation

/// Segment vu par les statistiques (indépendant de SwiftData, pour les tests).
public struct StatSegment: Equatable, Sendable {
    public var phase: Phase
    public var start: Date
    public var end: Date
    public var duration: TimeInterval
    public var tag: SessionTag?
    public var skipped: Bool

    public init(phase: Phase, start: Date, end: Date, duration: TimeInterval, tag: SessionTag? = nil, skipped: Bool = false) {
        self.phase = phase
        self.start = start
        self.end = end
        self.duration = duration
        self.tag = tag
        self.skipped = skipped
    }
}

/// Période du bilan.
public enum StatsPeriod: String, CaseIterable, Identifiable, Sendable {
    case day, week, month

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: String(localized: "Jour")
        case .week: String(localized: "Semaine")
        case .month: String(localized: "Mois")
        }
    }

    var component: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        }
    }

    /// Intervalle de la période qui contient `date`.
    public func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
        calendar.dateInterval(of: component, for: date) ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
    }

    /// Même période, décalée de `offset` (−1 = précédente).
    public func shifted(_ date: Date, by offset: Int, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: component, value: offset, to: date) ?? date
    }
}

/// Bilan d'une période.
public struct StatsSummary: Equatable, Sendable {
    public var focus: TimeInterval = 0
    public var breaks: TimeInterval = 0
    public var skippedBreaks: Int = 0
    public var focusByTag: [SessionTag?: TimeInterval] = [:]
    /// Focus par heure de la journée (0…23), toutes journées confondues.
    public var focusByHour: [Int: TimeInterval] = [:]
    /// Focus par jour (début de journée).
    public var focusByDay: [Date: TimeInterval] = [:]

    /// Part de pause pour une unité de focus (0,2 = 12 min de pause par heure de focus).
    public var breakRatio: Double { focus > 0 ? breaks / focus : 0 }

    /// Part du focus dans le temps total (focus + pauses).
    public var focusShare: Double { focus + breaks > 0 ? focus / (focus + breaks) : 0 }

    /// Nombre de jours où l'objectif a été atteint.
    public func daysReachingGoal(_ goal: TimeInterval) -> Int {
        focusByDay.values.filter { $0 >= goal }.count
    }
}

/// Agrégations du bilan. Fonctions pures.
public enum StatsEngine {

    /// Bilan des segments sur un intervalle. Un segment à cheval sur deux heures, deux jours
    /// ou sur le bord de la période est réparti au prorata.
    public static func summarize(_ segments: [StatSegment], in interval: DateInterval, calendar: Calendar = .current) -> StatsSummary {
        var summary = StatsSummary()
        for segment in segments {
            if segment.phase.isBreak, segment.skipped, interval.contains(segment.start) {
                summary.skippedBreaks += 1
            }
            guard segment.duration > 0 else { continue }
            let pieces = split(segment, in: interval, calendar: calendar)
            for piece in pieces {
                switch segment.phase {
                case .focus:
                    summary.focus += piece.duration
                    summary.focusByTag[segment.tag, default: 0] += piece.duration
                    summary.focusByHour[calendar.component(.hour, from: piece.start), default: 0] += piece.duration
                    summary.focusByDay[calendar.startOfDay(for: piece.start), default: 0] += piece.duration
                case .shortBreak, .longBreak:
                    summary.breaks += piece.duration
                case .step:
                    break
                }
            }
        }
        return summary
    }

    /// Découpe un segment en morceaux d'une heure au plus, limités à l'intervalle.
    /// La durée réelle (temps figé exclu) est répartie au prorata du temps écoulé.
    static func split(_ segment: StatSegment, in interval: DateInterval, calendar: Calendar) -> [(start: Date, duration: TimeInterval)] {
        let wall = segment.end.timeIntervalSince(segment.start)
        guard wall > 0 else {
            return interval.contains(segment.start) ? [(segment.start, segment.duration)] : []
        }
        let scale = segment.duration / wall
        var pieces: [(Date, TimeInterval)] = []
        var cursor = max(segment.start, interval.start)
        let stop = min(segment.end, interval.end)
        while cursor < stop {
            let nextHour = calendar.dateInterval(of: .hour, for: cursor)?.end ?? stop
            let pieceEnd = min(nextHour, stop)
            pieces.append((cursor, pieceEnd.timeIntervalSince(cursor) * scale))
            cursor = pieceEnd
        }
        return pieces
    }

    /// Focus total d'une journée.
    public static func focusOnDay(_ segments: [StatSegment], day: Date, calendar: Calendar = .current) -> TimeInterval {
        summarize(segments, in: StatsPeriod.day.interval(containing: day, calendar: calendar), calendar: calendar).focus
    }
}

/// Où en est la journée par rapport à l'objectif et au plafond.
public enum DailyGoalStatus: Equatable, Sendable {
    case inProgress(Double)
    case goalReached
    case overCap

    public static func evaluate(focus: TimeInterval, goalMinutes: Double, capMinutes: Double?) -> DailyGoalStatus {
        if let cap = capMinutes, focus >= cap * 60 { return .overCap }
        if focus >= goalMinutes * 60 { return .goalReached }
        return .inProgress(goalMinutes > 0 ? focus / (goalMinutes * 60) : 0)
    }

    /// Message bienveillant (jamais culpabilisant).
    public var message: String? {
        switch self {
        case .inProgress: nil
        case .goalReached: String(localized: "Objectif du jour atteint. Bravo, tout le reste est du bonus !")
        case .overCap: String(localized: "Grosse journée ! Il est peut-être temps de lever le pied pour aujourd'hui.")
        }
    }
}
