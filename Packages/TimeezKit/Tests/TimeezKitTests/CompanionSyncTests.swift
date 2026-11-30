import XCTest
import SwiftData
@testable import TimeezKit

/// Synchro iPhone ↔ montre : ce qui ne dépend pas de WatchConnectivity.
final class CompanionSyncTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 4_000_000)

    @MainActor
    func testLibraryReplacedOnlyWhenNewer() throws {
        let phoneContainer = TimeezDatabase.makeContainer(inMemory: true)
        let watchContainer = TimeezDatabase.makeContainer(inMemory: true)
        let phone = phoneContainer.mainContext
        let watch = watchContainer.mainContext
        for t in LibrarySeeder.defaultTemplates() { phone.insert(t) }
        let custom = TemplateRecord(name: "Écriture", mode: .flowmodoro, isFavorite: true, sortIndex: 3)
        phone.insert(custom)
        try phone.save()

        LibrarySnapshot.localStamp = t0
        let library = LibrarySnapshot.current(phone)
        XCTAssertEqual(library.templates.count, 4)

        // Côté montre : bibliothèque plus ancienne → remplacée.
        watch.insert(TemplateRecord(name: "Ancien"))
        try watch.save()
        LibrarySnapshot.localStamp = t0.addingTimeInterval(-60)
        XCTAssertTrue(library.applyIfNewer(to: watch))
        let names = try watch.fetch(FetchDescriptor<TemplateRecord>(sortBy: [SortDescriptor(\.sortIndex)])).map(\.name)
        XCTAssertEqual(names, ["Deep work", "Révisions", "Mails", "Écriture"])
        let copied = try XCTUnwrap(watch.fetch(FetchDescriptor<TemplateRecord>()).first { $0.name == "Écriture" })
        XCTAssertEqual(copied.id, custom.id, "Mêmes identifiants des deux côtés")
        XCTAssertEqual(copied.mode, .flowmodoro)
        XCTAssertTrue(copied.isFavorite)
        XCTAssertEqual(LibrarySnapshot.localStamp, t0)

        // Une copie identique ou plus ancienne n'est pas réappliquée.
        XCTAssertFalse(library.applyIfNewer(to: watch))
    }

    @MainActor
    func testWatchSessionMergesIntoPhoneHistoryWithoutDuplicates() throws {
        let watchContainer = TimeezDatabase.makeContainer(inMemory: true)
        let phoneContainer = TimeezDatabase.makeContainer(inMemory: true)
        let watch = watchContainer.mainContext
        let phone = phoneContainer.mainContext
        let watchHistory = HistoryStore(context: watch)
        let phoneHistory = HistoryStore(context: phone)
        let id = UUID()
        let config = SessionConfig(mode: .pomodoro, title: "Révisions", tag: .study)
        func focus(_ start: TimeInterval) -> SegmentEvent {
            SegmentEvent(sessionID: id, phase: .focus, title: "", stepID: nil, startedAt: t0.addingTimeInterval(start), endedAt: t0.addingTimeInterval(start + 1500), duration: 1500, planned: 1500, skipped: false)
        }
        // La session a été lancée sur la montre ; l'iPhone l'a vue passer et a fait une phase.
        watchHistory.record(.sessionStarted(id: id, config: config, at: t0))
        watchHistory.record(.segment(focus(0)))
        phoneHistory.record(.sessionStarted(id: id, config: config, at: t0))
        phoneHistory.record(.segment(focus(1800)))
        // Fin de phase automatique enregistrée des deux côtés : un seul segment.
        watchHistory.record(.segment(focus(1800)))
        watchHistory.record(.sessionEnded(id: id, at: t0.addingTimeInterval(3300), completed: true))

        var sent: SessionTransfer?
        watchHistory.onSessionChanged = { sent = SessionTransfer($0) }
        watchHistory.record(.sessionEnded(id: id, at: t0.addingTimeInterval(3300), completed: true))
        let transfer = try XCTUnwrap(sent)
        // Aller-retour JSON, comme via WatchConnectivity.
        let decoded = try JSONDecoder().decode(SessionTransfer.self, from: JSONEncoder().encode(transfer))
        decoded.merge(into: phone)
        decoded.merge(into: phone)

        let sessions = try phone.fetch(FetchDescriptor<SessionRecord>())
        XCTAssertEqual(sessions.count, 1)
        let session = try XCTUnwrap(sessions.first)
        XCTAssertEqual(session.sortedSegments.count, 2)
        XCTAssertEqual(session.focusDuration, 3000)
        XCTAssertEqual(session.endedAt, t0.addingTimeInterval(3300))
        XCTAssertTrue(session.completed)
        XCTAssertEqual(session.tag, .study)
    }

    @MainActor
    func testRemoteSessionIsCreatedInLocalHistory() throws {
        final class FakeSync: TimerSync {
            var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)?
            var onStatusChange: (@MainActor (SyncStatus) -> Void)?
            var pushed: [TimerSnapshot] = []
            func start() {}
            func push(_ snapshot: TimerSnapshot) { pushed.append(snapshot) }
            func refresh() {}
        }
        let sync = FakeSync()
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(sync: sync, preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        let container = TimeezDatabase.makeContainer(inMemory: true)
        let history = HistoryStore(context: container.mainContext)
        store.recorder = history

        // La montre lance « Deep work ».
        var remote = TimerEngine.initialSnapshot(config: SessionConfig(mode: .flowmodoro, title: "Deep work"))
        remote = TimerEngine.reduce(remote, action: .start, strategy: remote.config.makeStrategy(), now: .now, deviceID: "watch")
        sync.onRemoteSnapshot?(remote)
        XCTAssertEqual(store.snapshot.sessionID, remote.sessionID)
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertTrue(sync.pushed.isEmpty, "Un état reçu n'est pas renvoyé")
        XCTAssertEqual(history.session(remote.sessionID)?.title, "Deep work")

        // L'iPhone prend la pause : l'état est publié, le segment rattaché à la session.
        store.primaryAction(now: .now.addingTimeInterval(600))
        XCTAssertEqual(store.snapshot.phase, .shortBreak)
        XCTAssertEqual(sync.pushed.last?.phase, .shortBreak)
        XCTAssertEqual(history.session(remote.sessionID)?.sortedSegments.count, 1)
    }
}
