import Foundation
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Programme les notifications locales liées à la session en cours :
/// fin de phase, rappel doux de focus long, alerte « pas de vraie pause depuis longtemps ».
/// Chaque appareil les reprogramme à chaque changement d'état : l'alerte arrive
/// à l'heure exacte même si l'app est fermée.
public final class PhaseNotifier: @unchecked Sendable {
    static let phaseEndID = "timeez.phase-end"
    static let longFocusID = "timeez.long-focus"
    static let noBreakID = "timeez.no-break"

    public init() {}

    public func requestAuthorization() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }

    /// - Parameter noBreakSince: début de la période sans vraie pause (pour l'alerte de 2 h), ou `nil`.
    public func schedule(for snapshot: TimerSnapshot, noBreakSince: Date? = nil, now: Date = .now) {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.phaseEndID, Self.longFocusID, Self.noBreakID])
        guard !snapshot.isOver, let startedAt = snapshot.startedAt else { return }

        if let endDate = snapshot.endDate, endDate > now {
            let content = UNMutableNotificationContent()
            content.title = Self.endTitle(for: snapshot)
            content.body = Self.endBody(for: snapshot)
            content.sound = .default
            add(center, id: Self.phaseEndID, content: content, at: endDate, now: now)
        }

        if snapshot.phase == .focus, snapshot.plannedDuration == nil,
           let minutes = snapshot.config.flowmodoro.longFocusReminderMinutes, snapshot.mode == .flowmodoro {
            let fire = startedAt.addingTimeInterval(minutes * 60 - snapshot.accumulated)
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Beau focus !")
            content.body = String(localized: "Ça fait \(Int(minutes)) min que tu es concentré. Une pause quand tu veux, rien ne presse.")
            add(center, id: Self.longFocusID, content: content, at: fire, now: now)
        }

        if snapshot.phase == .focus, let noBreakSince {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Et si tu soufflais un peu ?")
            content.body = String(localized: "Deux heures sans vraie pause. Quelques minutes loin de l'écran font du bien.")
            add(center, id: Self.noBreakID, content: content, at: noBreakSince.addingTimeInterval(2 * 3600), now: now)
        }
        #endif
    }

    #if canImport(UserNotifications)
    private func add(_ center: UNUserNotificationCenter, id: String, content: UNNotificationContent, at date: Date, now: Date) {
        let delay = date.timeIntervalSince(now)
        guard delay > 0 else { return }
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
    #endif

    static func endTitle(for snapshot: TimerSnapshot) -> String {
        if snapshot.mode == .routine, let item = snapshot.currentItem {
            return String(localized: "\(item.title) : terminé")
        }
        return snapshot.phase == .focus ? String(localized: "Focus terminé") : String(localized: "Pause terminée")
    }

    static func endBody(for snapshot: TimerSnapshot) -> String {
        if snapshot.mode == .routine {
            return snapshot.nextItem.map { String(localized: "Ensuite : \($0.title)") } ?? String(localized: "C'était la dernière étape. Bravo !")
        }
        return snapshot.phase == .focus
            ? String(localized: "Bravo ! Prends une pause bien méritée.")
            : String(localized: "C'est reparti pour un focus.")
    }
}
