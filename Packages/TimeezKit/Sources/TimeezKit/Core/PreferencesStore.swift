import Foundation

/// Préférences de l'utilisateur, partagées entre ses appareils via
/// `NSUbiquitousKeyValueStore` (iCloud clé-valeur), avec copie locale.
public struct Preferences: Codable, Equatable, Sendable {
    public var pomodoro: PomodoroSettings
    /// Enchaîner automatiquement sur la phase suivante.
    public var autoStartNext: Bool
    public var updatedAt: Date

    public init(pomodoro: PomodoroSettings = .standard, autoStartNext: Bool = false, updatedAt: Date = .distantPast) {
        self.pomodoro = pomodoro
        self.autoStartNext = autoStartNext
        self.updatedAt = updatedAt
    }
}

public final class PreferencesStore: @unchecked Sendable {
    private static let key = "timeez.preferences"
    private let local: UserDefaults
    private let cloud: NSUbiquitousKeyValueStore?
    private var observer: NSObjectProtocol?

    /// Appelé quand un autre appareil a modifié les préférences.
    public var onRemoteChange: (@MainActor (Preferences) -> Void)?

    public init(local: UserDefaults = .standard, useICloud: Bool = true) {
        self.local = local
        self.cloud = useICloud ? NSUbiquitousKeyValueStore.default : nil
        if let cloud {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: cloud,
                queue: .main
            ) { [weak self] _ in
                guard let self, let remote = self.decode(self.cloud?.data(forKey: Self.key)) else { return }
                self.local.set(self.cloud?.data(forKey: Self.key), forKey: Self.key)
                MainActor.assumeIsolated { self.onRemoteChange?(remote) }
            }
            cloud.synchronize()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    public func load() -> Preferences {
        let candidates = [decode(local.data(forKey: Self.key)), decode(cloud?.data(forKey: Self.key))].compactMap { $0 }
        return candidates.max(by: { $0.updatedAt < $1.updatedAt }) ?? Preferences()
    }

    public func save(_ preferences: Preferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        local.set(data, forKey: Self.key)
        cloud?.set(data, forKey: Self.key)
    }

    private func decode(_ data: Data?) -> Preferences? {
        data.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
    }
}
