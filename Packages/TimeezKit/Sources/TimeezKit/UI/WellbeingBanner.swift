import SwiftUI

/// Messages bienveillants pendant le focus : long moment sans vraie pause.
struct WellbeingBanner: View {
    var store: TimerStore
    var now: Date

    var body: some View {
        if let message {
            Label(message, systemImage: "leaf")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.surface, in: Capsule())
                .transition(.opacity)
        }
    }

    private var message: String? {
        if store.preferences.breakReminderEnabled,
           let without = store.timeWithoutBreak(at: now), without >= BreakTracker.alertAfter {
            return String(localized: "Deux heures sans vraie pause. Et si tu soufflais un peu ?")
        }
        return nil
    }
}
