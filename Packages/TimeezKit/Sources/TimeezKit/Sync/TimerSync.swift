import Foundation

/// État de la synchronisation, affiché discrètement dans l'interface.
public enum SyncStatus: Equatable, Sendable {
    case idle
    case syncing
    case upToDate(Date)
    case accountUnavailable
    /// Synchronisation désactivée (pas de compte Apple Developer / iCloud non configuré).
    case disabled
    case error(String)
}

/// Transport de l'état du timer entre appareils.
/// L'implémentation de production est `CloudKitTimerSync` ; `LocalOnlySync`
/// sert aux aperçus SwiftUI et aux tests.
public protocol TimerSync: AnyObject {
    /// Appelé quand un autre appareil a publié un nouvel état.
    var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)? { get set }
    var onStatusChange: (@MainActor (SyncStatus) -> Void)? { get set }

    func start()
    /// Publie l'état local (le plus récent remplace les précédents en attente).
    func push(_ snapshot: TimerSnapshot)
    /// Force une récupération (au retour au premier plan par exemple).
    func refresh()
}

/// Aucune synchronisation : pour les aperçus, les tests, ou sans compte iCloud.
public final class LocalOnlySync: TimerSync {
    public var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)?
    public var onStatusChange: (@MainActor (SyncStatus) -> Void)?
    public init() {}
    public func start() {
        Task { @MainActor [weak self] in self?.onStatusChange?(.disabled) }
    }
    public func push(_ snapshot: TimerSnapshot) {}
    public func refresh() {}
}
