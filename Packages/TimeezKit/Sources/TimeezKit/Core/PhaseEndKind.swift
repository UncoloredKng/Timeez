import Foundation

/// Nature d'une fin de phase, pour choisir la vibration et le texte de la notification.
public enum PhaseEndKind: String, Equatable, Sendable {
    case focusEnded
    case breakEnded
    case stepEnded
    case routineEnded

    /// Ce qui se termine quand `snapshot` atteint sa fin.
    public static func of(_ snapshot: TimerSnapshot) -> PhaseEndKind {
        if snapshot.mode == .routine {
            return snapshot.nextItem == nil ? .routineEnded : .stepEnded
        }
        return snapshot.phase.isBreak ? .breakEnded : .focusEnded
    }

    /// Catégorie de notification (une par type, pour les distinguer).
    public var notificationCategory: String { "TIMEEZ_END_\(rawValue.uppercased())" }
}
