import SwiftUI
import SwiftData

/// Messages bienveillants pendant le focus : objectif atteint, plafond dépassé,
/// long moment sans vraie pause. Jamais de culpabilisation.
struct WellbeingBanner: View {
    var store: TimerStore
    var now: Date
    @Query private var todaySegments: [SegmentRecord]

    init(store: TimerStore, now: Date) {
        self.store = store
        self.now = now
        let start = Calendar.current.startOfDay(for: now)
        _todaySegments = Query(filter: #Predicate<SegmentRecord> { $0.endedAt >= start })
    }

    var body: some View {
        if let message {
            Label(message, systemImage: symbol)
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.surface, in: Capsule())
                .transition(.opacity)
        }
    }

    /// Focus du jour, y compris la phase en cours.
    private var focusToday: TimeInterval {
        let done = StatsEngine.focusOnDay(todaySegments.map(\.statSegment), day: now)
        let s = store.snapshot
        let current = (s.phase == .focus && !s.isOver) ? s.elapsed(at: now) : 0
        return done + current
    }

    private var status: DailyGoalStatus {
        DailyGoalStatus.evaluate(focus: focusToday, goalMinutes: store.preferences.dailyGoalMinutes, capMinutes: store.preferences.dailyCapMinutes)
    }

    private var message: String? {
        if store.preferences.breakReminderEnabled,
           let without = store.timeWithoutBreak(at: now), without >= BreakTracker.alertAfter {
            return String(localized: "Deux heures sans vraie pause. Et si tu soufflais un peu ?")
        }
        guard store.snapshot.phase == .focus || store.snapshot.isOver else { return nil }
        return status.message
    }

    private var symbol: String {
        switch status {
        case .goalReached: "star"
        default: "leaf"
        }
    }
}
