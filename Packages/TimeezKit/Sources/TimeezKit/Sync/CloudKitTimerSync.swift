#if canImport(CloudKit)
import CloudKit
import Foundation
import os

/// Synchronisation temps réel via CloudKit (base privée de l'utilisateur).
///
/// - Un seul enregistrement `TimerState/current-timer` dans la zone `Timeez`.
/// - L'état est stocké en JSON (`payload`) : on peut faire évoluer le modèle
///   (Flowmodoro…) sans toucher au schéma CloudKit.
/// - `CKSyncEngine` gère l'abonnement aux changements et les notifications push
///   silencieuses : quand un appareil écrit, les autres sont prévenus en quelques
///   secondes et récupèrent le nouvel état.
/// - Les conflits sont résolus par « le plus récent gagne » (`updatedAt`).
public final class CloudKitTimerSync: NSObject, TimerSync, CKSyncEngineDelegate, @unchecked Sendable {

    public static let recordType = "TimerState"
    public static let zoneID = CKRecordZone.ID(zoneName: "Timeez", ownerName: CKCurrentUserDefaultName)
    public static let recordID = CKRecord.ID(recordName: "current-timer", zoneID: zoneID)

    public var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)?
    public var onStatusChange: (@MainActor (SyncStatus) -> Void)?

    private let container: CKContainer
    private let defaults: UserDefaults
    private let log = Logger(subsystem: "Timeez", category: "CloudKitSync")

    private let lock = NSLock()
    private var engine: CKSyncEngine?
    /// Dernier état local à envoyer.
    private var pendingSnapshot: TimerSnapshot?
    /// Dernière version connue de l'enregistrement serveur (pour ses métadonnées système).
    private var serverRecord: CKRecord?

    private enum Keys {
        static let engineState = "timeez.cloudkit.engineState"
        static let systemFields = "timeez.cloudkit.systemFields"
    }

    public init(containerIdentifier: String, defaults: UserDefaults = .standard) {
        self.container = CKContainer(identifier: containerIdentifier)
        self.defaults = defaults
        super.init()
        self.serverRecord = Self.loadSystemFields(from: defaults)
    }

    // MARK: - TimerSync

    public func start() {
        let alreadyStarted = lock.withLock { self.engine != nil }
        guard !alreadyStarted else { return }

        var configuration = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: loadEngineState(),
            delegate: self
        )
        configuration.automaticallySync = true
        let engine = CKSyncEngine(configuration)
        lock.withLock { self.engine = engine }

        // Idempotent : CloudKit ignore la création d'une zone qui existe déjà.
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])

        container.accountStatus { [weak self] status, _ in
            guard let self else { return }
            if status != .available { self.report(.accountUnavailable) }
        }
        refresh()
    }

    public func push(_ snapshot: TimerSnapshot) {
        let engine = lock.withLock { () -> CKSyncEngine? in
            pendingSnapshot = snapshot
            return self.engine
        }
        guard let engine else { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(Self.recordID)])
        report(.syncing)
        // On n'attend pas le planificateur automatique : envoi immédiat pour la réactivité.
        Task { try? await engine.sendChanges() }
    }

    public func refresh() {
        guard let engine = lock.withLock({ self.engine }) else { return }
        Task { try? await engine.fetchChanges() }
    }

    // MARK: - CKSyncEngineDelegate

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case let .stateUpdate(update):
            saveEngineState(update.stateSerialization)

        case let .accountChange(change):
            switch change.changeType {
            case .signIn:
                syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            case .signOut, .switchAccounts:
                setServerRecord(nil)
                report(.accountUnavailable)
            @unknown default:
                break
            }

        case let .fetchedRecordZoneChanges(changes):
            for modification in changes.modifications where modification.record.recordID == Self.recordID {
                receive(modification.record)
            }
            report(.upToDate(Date()))

        case let .sentRecordZoneChanges(sent):
            for record in sent.savedRecords where record.recordID == Self.recordID {
                setServerRecord(record)
            }
            for failure in sent.failedRecordSaves {
                handleFailedSave(failure, syncEngine: syncEngine)
            }
            if sent.failedRecordSaves.isEmpty { report(.upToDate(Date())) }

        default:
            break
        }
    }

    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let scope = context.options.scope
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { scope.contains($0) }
        guard !changes.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [weak self] recordID in
            self?.makeRecord(for: recordID)
        }
    }

    // MARK: - Enregistrements

    private func makeRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard recordID == Self.recordID else { return nil }
        return lock.withLock { () -> CKRecord? in
            guard let snapshot = pendingSnapshot,
                  let payload = try? JSONEncoder().encode(snapshot) else { return nil }
            // Ne jamais écraser une version serveur plus récente par un état local périmé.
            if let server = serverRecord.flatMap(Self.snapshot(from:)),
               TimerEngine.merge(local: snapshot, remote: server) != snapshot {
                return nil
            }
            let record = serverRecord ?? CKRecord(recordType: Self.recordType, recordID: recordID)
            record["payload"] = payload as CKRecordValue
            record["updatedAt"] = snapshot.updatedAt as CKRecordValue
            record["updatedBy"] = snapshot.updatedBy as CKRecordValue
            return record
        }
    }

    private func receive(_ record: CKRecord) {
        setServerRecord(record)
        guard let snapshot = Self.snapshot(from: record) else {
            log.error("Enregistrement TimerState illisible")
            return
        }
        deliver(snapshot)
    }

    private func handleFailedSave(_ failure: CKSyncEngine.Event.SentRecordZoneChanges.FailedRecordSave, syncEngine: CKSyncEngine) {
        let recordID = failure.record.recordID
        switch failure.error.code {
        case .serverRecordChanged:
            // Un autre appareil a écrit entre-temps : on garde la version la plus récente.
            guard let server = failure.error.serverRecord else { return }
            setServerRecord(server)
            let remote = Self.snapshot(from: server)
            let local = lock.withLock { pendingSnapshot }
            if let remote, let local, TimerEngine.merge(local: local, remote: remote) == local, local != remote {
                syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])
            } else if let remote {
                deliver(remote)
            }

        case .zoneNotFound:
            setServerRecord(nil)
            syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])

        case .unknownItem:
            setServerRecord(nil)
            syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID)])

        case .networkFailure, .networkUnavailable, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            // CKSyncEngine réessaie automatiquement.
            report(.syncing)

        default:
            log.error("Échec d'envoi CloudKit : \(failure.error.localizedDescription)")
            report(.error(failure.error.localizedDescription))
        }
    }

    private static func snapshot(from record: CKRecord) -> TimerSnapshot? {
        guard let data = record["payload"] as? Data else { return nil }
        return try? JSONDecoder().decode(TimerSnapshot.self, from: data)
    }

    // MARK: - Persistance locale des métadonnées

    private func setServerRecord(_ record: CKRecord?) {
        lock.withLock { serverRecord = record }
        if let record {
            let coder = NSKeyedArchiver(requiringSecureCoding: true)
            record.encodeSystemFields(with: coder)
            defaults.set(coder.encodedData, forKey: Keys.systemFields)
        } else {
            defaults.removeObject(forKey: Keys.systemFields)
        }
    }

    private static func loadSystemFields(from defaults: UserDefaults) -> CKRecord? {
        guard let data = defaults.data(forKey: Keys.systemFields),
              let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    private func loadEngineState() -> CKSyncEngine.State.Serialization? {
        guard let data = defaults.data(forKey: Keys.engineState) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveEngineState(_ state: CKSyncEngine.State.Serialization) {
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Keys.engineState)
        }
    }

    // MARK: - Remontée vers l'interface

    private func deliver(_ snapshot: TimerSnapshot) {
        Task { @MainActor [weak self] in self?.onRemoteSnapshot?(snapshot) }
    }

    private func report(_ status: SyncStatus) {
        Task { @MainActor [weak self] in self?.onStatusChange?(status) }
    }
}
#endif
