import Foundation
import SwiftData
#if canImport(UserNotifications)
import UserNotifications
#endif

/// Rappels des routines planifiées : notification locale avec l'action « Démarrer ».
@MainActor
public enum RoutineReminders {
    nonisolated static let category = "TIMEEZ_ROUTINE"
    nonisolated static let startAction = "TIMEEZ_ROUTINE_START"
    nonisolated static let prefix = "timeez.routine."

    /// Déclare la catégorie de notification (action « Démarrer »).
    public static func registerCategory() {
        #if canImport(UserNotifications)
        let start = UNNotificationAction(identifier: startAction, title: String(localized: "Démarrer"), options: [.foreground])
        let category = UNNotificationCategory(identifier: category, actions: [start], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
        #endif
    }

    /// Reprogramme tous les rappels à partir des routines enregistrées.
    public static func reschedule(_ context: ModelContext) {
        let routines = (try? context.fetch(FetchDescriptor<RoutineRecord>())) ?? []
        let requests = routines.flatMap { requestsFor($0) }
        #if canImport(UserNotifications)
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { pending in
            let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for request in requests { center.add(request) }
        }
        #endif
    }

    #if canImport(UserNotifications)
    static func requestsFor(_ routine: RoutineRecord) -> [UNNotificationRequest] {
        guard let schedule = routine.schedule, schedule.reminderEnabled else { return [] }
        let duration = routine.plan.plannedDuration
        let start = schedule.startTime(forDuration: duration)
        let previousDay = schedule.startsPreviousDay(forDuration: duration)
        return schedule.weekdays.sorted().map { weekday in
            var components = DateComponents()
            components.weekday = previousDay ? (weekday + 5) % 7 + 1 : weekday
            components.hour = start.hour
            components.minute = start.minute
            let content = UNMutableNotificationContent()
            content.title = routine.name
            content.body = schedule.anchor == .end
                ? String(localized: "C'est l'heure de commencer pour finir à \(String(format: "%02d:%02d", schedule.hour, schedule.minute)).")
                : String(localized: "C'est l'heure de ta routine (\(formatMinutes(duration))).")
            content.sound = .default
            content.categoryIdentifier = category
            content.userInfo = ["routineID": routine.id.uuidString]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            return UNNotificationRequest(identifier: "\(prefix)\(routine.id.uuidString).\(weekday)", content: content, trigger: trigger)
        }
    }
    #else
    static func requestsFor(_ routine: RoutineRecord) -> [Never] { [] }
    #endif
}

#if canImport(UserNotifications)
/// Reçoit les réponses aux notifications (action « Démarrer » d'une routine)
/// et affiche les notifications même quand l'app est ouverte.
public final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    public static let shared = NotificationRouter()

    /// Routine demandée avant que l'interface soit prête (lancement à froid).
    @MainActor public var pendingRoutineID: UUID?

    public func install() {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in RoutineReminders.registerCategory() }
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let raw = info["routineID"] as? String, let id = UUID(uuidString: raw) else { return }
        guard response.actionIdentifier == RoutineReminders.startAction || response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await MainActor.run {
            pendingRoutineID = id
            NotificationCenter.default.post(name: .timeezStartRoutine, object: id)
        }
    }
}
#endif
