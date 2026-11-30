import Foundation

/// Contrôle « Toujours concentré ? » pendant un focus.
///
/// Sans l'API Screen Time (compte payant), on ne peut pas voir si le téléphone est utilisé.
/// On demande donc régulièrement : toutes les `interval` minutes de focus sans réponse,
/// une notification « Toujours concentré ? » ; une relance 5 min plus tard ; sans réponse
/// 10 min après la question, la session est considérée oubliée : elle est arrêtée à l'heure
/// de la question, et le temps écoulé depuis est marqué « non confirmé ».
public struct FocusCheck: Equatable, Sendable {
    public static let reminderDelay: TimeInterval = 5 * 60
    public static let giveUpDelay: TimeInterval = 10 * 60
    public static let intervalRange: ClosedRange<Double> = 10...90

    public enum Status: Equatable, Sendable {
        /// Pas de question en attente ; prochaine question à cette heure.
        case nextCheck(Date)
        /// Question posée à cette heure, sans réponse pour l'instant.
        case awaitingAnswer(since: Date)
        /// Sans réponse : session oubliée depuis la question.
        case forgotten(since: Date)
    }

    public var intervalMinutes: Double

    public init(intervalMinutes: Double) {
        self.intervalMinutes = intervalMinutes.clamped(to: Self.intervalRange)
    }

    /// Heure de la prochaine question pour un focus en cours, ou `nil` hors focus.
    public func checkTime(for s: TimerSnapshot) -> Date? {
        guard s.phase == .focus, s.mode != .routine || s.currentItem?.phase == .focus,
              !s.isOver, let startedAt = s.startedAt else { return nil }
        let base = max(startedAt, s.focusConfirmedAt ?? startedAt)
        let check = base.addingTimeInterval(intervalMinutes * 60)
        // Un focus minuté qui se termine avant : pas de question, la fin de phase suffit.
        if let end = s.endDate, end <= check { return nil }
        return check
    }

    public func status(of s: TimerSnapshot, now: Date) -> Status? {
        guard let check = checkTime(for: s) else { return nil }
        if now < check { return .nextCheck(check) }
        if now < check.addingTimeInterval(Self.giveUpDelay) { return .awaitingAnswer(since: check) }
        return .forgotten(since: check)
    }

    /// Notifications à programmer : la question puis sa relance.
    public func notificationTimes(for s: TimerSnapshot) -> [Date] {
        guard let check = checkTime(for: s) else { return [] }
        return [check, check.addingTimeInterval(Self.reminderDelay)]
    }
}
