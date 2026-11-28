import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Palette « minimaliste chaleureuse » : fonds crème / brun profond,
/// terracotta pour le focus, sauge pour les pauses.
public enum Theme {
    public static let background = Color.dynamic(light: 0xF7F1E8, dark: 0x1C1916)
    public static let surface = Color.dynamic(light: 0xFFFBF5, dark: 0x27221E)
    public static let textPrimary = Color.dynamic(light: 0x3A2F28, dark: 0xF3EADF)
    public static let textSecondary = Color.dynamic(light: 0x8A7B6F, dark: 0xA89A8C)
    public static let track = Color.dynamic(light: 0xEADFD2, dark: 0x3A322C)

    public static let focus = Color.dynamic(light: 0xD9704F, dark: 0xE8865F)
    public static let shortBreak = Color.dynamic(light: 0x7FA287, dark: 0x93B89B)
    public static let longBreak = Color.dynamic(light: 0x6F92A8, dark: 0x8AAEC4)
    public static let step = Color.dynamic(light: 0xC0954F, dark: 0xD8B06A)
    public static let success = Color.dynamic(light: 0x6E9A76, dark: 0x93B89B)

    public static func accent(for phase: Phase) -> Color {
        switch phase {
        case .focus: focus
        case .shortBreak: shortBreak
        case .longBreak: longBreak
        case .step: step
        }
    }

    /// Couleurs proposées pour les templates et les routines.
    public static let palette: [Int] = [0xD9704F, 0x7FA287, 0x6F92A8, 0xC0954F, 0x9C6B8E, 0x8A7B6F, 0xC65D6E, 0x5E8C8A]

    /// Icônes proposées pour les templates, routines et étapes.
    public static let symbols: [String] = [
        "flame.fill", "brain.head.profile", "book.fill", "envelope.fill", "pencil", "laptopcomputer",
        "lightbulb.fill", "paintbrush.fill", "music.note", "figure.run", "dumbbell.fill", "figure.yoga",
        "sun.max.fill", "moon.fill", "cup.and.saucer.fill", "leaf.fill", "drop.fill", "bed.double.fill",
        "checkmark.circle", "timer", "wind", "heart.fill", "house.fill", "cart.fill",
        "shower.fill", "fork.knife", "list.bullet", "calendar", "phone.fill", "star.fill",
    ]

    public static func color(hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    public static func timeFont(size: CGFloat) -> Font {
        .system(size: size, weight: .light, design: .rounded).monospacedDigit()
    }
}

extension Phase {
    public var title: LocalizedStringKey {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Petite pause"
        case .longBreak: "Grande pause"
        case .step: "Étape"
        }
    }

    public var symbol: String {
        switch self {
        case .focus: "flame.fill"
        case .shortBreak: "cup.and.saucer.fill"
        case .longBreak: "leaf.fill"
        case .step: "checkmark.circle"
        }
    }
}

extension TimerMode {
    public var title: LocalizedStringKey {
        switch self {
        case .pomodoro: "Pomodoro"
        case .flowmodoro: "Flowmodoro"
        case .routine: "Routine"
        }
    }
}

/// Formate une durée en « 24:59 » ou « 1:02:03 ».
/// Arrondi vers le haut pour un compte à rebours, vers le bas pour un temps écoulé.
public func formatDuration(_ interval: TimeInterval, countingUp: Bool = false) -> String {
    let total = Int(max(0, interval).rounded(countingUp ? .down : .up))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
}

// MARK: - Couleurs claires / sombres multiplateformes

extension Color {
    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(hex: dark) : NSColor(hex: light)
        })
        #elseif os(watchOS)
        // L'Apple Watch est toujours en mode sombre.
        return Color(uiColor: UIColor(hex: dark))
        #else
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
        #endif
    }
}

#if os(macOS)
private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#else
private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
#endif
