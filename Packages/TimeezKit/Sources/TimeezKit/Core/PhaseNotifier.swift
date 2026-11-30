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
    static let checkIDs = ["timeez.check.ask", "timeez.check.remind"]
    public static let focusCheckCategory = "TIMEEZ_FOCUS_CHECK"
    public static let focusCheckContinue = "TIMEEZ_FOCUS_CONTINUE"
    public static let focusCheckStop = "TIMEEZ_FOCUS_STOP"

    public init() {}

    public func requestAuthorization() {
        #if canImport(UserNotifications)
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }

    /// - Parameter noBreakAlert: heure de l'alerte « 2 h sans vraie pause », ou `nil`.
    /// - Parameter focusChecks: heures des questions « Toujours concentré ? » (question puis relance).
    public func schedule(for snapshot: TimerSnapshot, noBreakAlert: Date? = nil, focusChecks: [Date] = [], now: Date = .now) {
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.phaseEndID, Self.longFocusID, Self.noBreakID] + Self.checkIDs)
        guard !snapshot.isOver, let startedAt = snapshot.startedAt else { return }

        if let endDate = snapshot.endDate, endDate > now {
            let content = UNMutableNotificationContent()
            content.title = Self.endTitle(for: snapshot)
            content.body = Self.endBody(for: snapshot)
            content.sound = .default
            content.categoryIdentifier = PhaseEndKind.of(snapshot).notificationCategory
            content.threadIdentifier = "timeez.phase"
            if #available(iOS 15.0, watchOS 8.0, macOS 12.0, *) { content.interruptionLevel = .active }
            add(center, id: Self.phaseEndID, content: content, at: endDate, now: now)
        }

        if snapshot.phase == .focus, snapshot.plannedDuration == nil,
           let minutes = snapshot.config.flowmodoro.longFocusReminderMinutes, snapshot.mode == .flowmodoro {
            let fire = startedAt.addingTimeInterval(minutes * 60 - snapshot.accumulated)
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Beau focus !")
            content.body = String(localized: "Ça fait \(Int(minutes)) min que tu es concentré. Une pause quand tu veux, rien ne presse.")
            content.sound = .default
            add(center, id: Self.longFocusID, content: content, at: fire, now: now)
        }

        for (index, date) in focusChecks.prefix(Self.checkIDs.count).enumerated() {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Toujours concentré ?")
            content.body = index == 0
                ? String(localized: "Ta session « \(snapshot.config.title) » tourne toujours. Tu continues ?")
                : String(localized: "Sans réponse, la session sera arrêtée à l'heure de la première question.")
            content.sound = .default
            content.categoryIdentifier = Self.focusCheckCategory
            add(center, id: Self.checkIDs[index], content: content, at: date, now: now)
        }

        if snapshot.phase == .focus, let noBreakAlert {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Et si tu soufflais un peu ?")
            content.body = String(localized: "Deux heures sans vraie pause. Quelques minutes loin de l'écran font du bien.")
            content.sound = .default
            add(center, id: Self.noBreakID, content: content, at: noBreakAlert, now: now)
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
            if snapshot.nextItem == nil { return String(localized: "\(snapshot.config.title) terminée") }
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
