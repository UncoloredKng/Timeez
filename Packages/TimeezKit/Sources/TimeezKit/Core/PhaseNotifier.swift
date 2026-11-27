import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Programme une notification locale à la fin de la phase en cours.
/// Chaque appareil la reprogramme à chaque changement d'état : l'alerte arrive
/// à l'heure exacte même si l'app est fermée.
public final class PhaseNotifier: @unchecked Sendable {
    private static let identifier = "timeez.phase-end"

    public init() {}

    public func requestAuthorization() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }

    public func schedule(for snapshot: TimerSnapshot, now: Date = .now) {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
        guard let endDate = snapshot.endDate, endDate > now else { return }

        let content = UNMutableNotificationContent()
        content.title = snapshot.phase == .focus ? String(localized: "Focus terminé") : String(localized: "Pause terminée")
        content.body = snapshot.phase == .focus
            ? String(localized: "Bravo ! Prends une pause bien méritée.")
            : String(localized: "C'est reparti pour un focus.")
        content.sound = .default

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: endDate.timeIntervalSince(now), repeats: false)
        center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
        #endif
    }
}
