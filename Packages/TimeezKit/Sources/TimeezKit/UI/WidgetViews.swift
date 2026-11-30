import SwiftUI

// MARK: - Commun

/// Temps affiché : compte à rebours ou chrono qui avance seul, sans mise à jour de l'app.
public struct TimeText {
    public init(state: WidgetTimerState) { self.state = state }

    let state: WidgetTimerState

    public var text: Text {
        if state.isRunning, let start = state.countdownStart, let end = state.countdownEnd, end > .now {
            return Text(timerInterval: start...end, countsDown: true)
        }
        if state.isRunning, let origin = state.countUpOrigin {
            return Text(origin, style: .timer)
        }
        return Text(Self.format(state.frozenTime))
    }

    static func format(_ interval: TimeInterval) -> String {
        let total = Int(max(0, interval))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

public enum WidgetPalette {
    public static let background = Color(red: 0.97, green: 0.945, blue: 0.91)
    public static let primary = Color(red: 0.227, green: 0.184, blue: 0.157)
    public static let secondary = Color(red: 0.54, green: 0.48, blue: 0.435)

    public static func accent(_ phase: Phase) -> Color {
        switch phase {
        case .focus: Color(red: 0.85, green: 0.44, blue: 0.31)
        case .shortBreak: Color(red: 0.5, green: 0.635, blue: 0.53)
        case .longBreak: Color(red: 0.435, green: 0.573, blue: 0.659)
        case .step: Color(red: 0.753, green: 0.584, blue: 0.31)
        }
    }
}

