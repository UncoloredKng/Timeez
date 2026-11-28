import Foundation

/// Suit le temps passé sans « vraie » pause, pour l'alerte douce des 2 h.
///
/// - Une vraie pause : une pause non sautée d'au moins `realBreakMinimum`,
///   ou une absence (aucune activité) d'au moins `idleGapMinimum`.
public struct BreakTracker: Codable, Equatable, Sendable {
    public static let realBreakMinimum: TimeInterval = 5 * 60
    public static let idleGapMinimum: TimeInterval = 15 * 60
    public static let alertAfter: TimeInterval = 2 * 3600

    /// Début de la période de travail en cours (sans vraie pause).
    public var streakStart: Date?
    /// Fin de la dernière activité enregistrée.
    public var lastActivity: Date?

    public init(streakStart: Date? = nil, lastActivity: Date? = nil) {
        self.streakStart = streakStart
        self.lastActivity = lastActivity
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
