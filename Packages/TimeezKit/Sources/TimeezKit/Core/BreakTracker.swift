import Foundation

/// Suit le temps passé sans « vraie » pause, pour l'alerte douce des 2 h.
///
/// - Une vraie pause : une pause non sautée d'au moins `realBreakMinimum` (10 min :
///   les petites pauses Pomodoro de 5 min ne remettent pas le compteur à zéro),
///   ou une absence (aucune activité) d'au moins `idleGapMinimum`.
public struct BreakTracker: Codable, Equatable, Sendable {
    public static let realBreakMinimum: TimeInterval = 10 * 60
    public static let idleGapMinimum: TimeInterval = 15 * 60
    public static let alertAfter: TimeInterval = 2 * 3600

    /// Début de la période de travail en cours (sans vraie pause).
    public var streakStart: Date?
    /// Fin de la dernière activité enregistrée.
    public var lastActivity: Date?
    /// Période (par son début) pour laquelle l'alerte a déjà été donnée.
    public var alertedStreak: Date?

    public init(streakStart: Date? = nil, lastActivity: Date? = nil, alertedStreak: Date? = nil) {
        self.streakStart = streakStart
        self.lastActivity = lastActivity
        self.alertedStreak = alertedStreak
    }

    /// Heure à laquelle programmer l'alerte « session trop longue » pendant un focus
    /// commencé à `focusStart`, ou `nil` si elle a déjà été donnée pour cette période.
    ///
    /// - Si les 2 h tombent dans le futur : à ce moment-là.
    /// - Si elles sont passées pendant ce focus : la notification est déjà partie.
    /// - Si elles sont passées pendant une pause trop courte : rattrapage une minute après.
    public mutating func nextAlert(focusStart: Date, now: Date) -> Date? {
        let since = noBreakSince(focusStart: focusStart)
        guard alertedStreak != since else { return nil }
        let due = since.addingTimeInterval(Self.alertAfter)
        if due > now { return due }
        alertedStreak = since
        if focusStart < due { return nil }
        return now.addingTimeInterval(60)
    }

    /// Prend en compte un segment terminé.
    public mutating func observe(_ segment: SegmentEvent) {
        if segment.phase.isBreak {
            if !segment.skipped, segment.duration >= Self.realBreakMinimum {
                streakStart = nil
            }
        } else if segment.duration > 0 {
            startStreakIfNeeded(at: segment.startedAt)
        }
        lastActivity = max(lastActivity ?? segment.endedAt, segment.endedAt)
    }

    /// Début de la période sans vraie pause, si un focus démarre à `focusStart`.
    public func noBreakSince(focusStart: Date) -> Date {
        if let lastActivity, focusStart.timeIntervalSince(lastActivity) >= Self.idleGapMinimum { return focusStart }
        return streakStart ?? focusStart
    }

    /// Temps sans vraie pause à l'instant `now`, pendant un focus commencé à `focusStart`.
    public func timeWithoutBreak(focusStart: Date, now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(noBreakSince(focusStart: focusStart)))
    }

    private mutating func startStreakIfNeeded(at start: Date) {
        if let lastActivity, start.timeIntervalSince(lastActivity) >= Self.idleGapMinimum {
            streakStart = start
        } else if streakStart == nil {
            streakStart = start
        }
    }
}
