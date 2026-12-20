import XCTest
import SwiftData
@testable import TimeezKit

final class SessionTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 2_000_000)

    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private func reduce(_ s: TimerSnapshot, _ a: TimerAction, at seconds: TimeInterval) -> TimerSnapshot {
        TimerEngine.reduce(s, action: a, strategy: s.config.makeStrategy(), now: at(seconds), deviceID: "A")
    }

    // MARK: - Pomodoro

    func testPomodoroStopsAfterTotalSessions() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(focusMinutes: 15, shortBreakMinutes: 3, totalSessions: 2)))
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: true), at: 900)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.plannedDuration, 180)
        s = reduce(s, .advance(autoStart: true), at: 1080)
        XCTAssertEqual(s.phase, .focus)
        s = reduce(s, .advance(autoStart: true), at: 1980)
        XCTAssertTrue(s.isOver, "Deux sessions : pas de pause après la dernière")
        XCTAssertEqual(s.completedFocusCount, 2)
        XCTAssertFalse(s.isRunning)
    }

    func testLongBreakCanBeDisabled() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(longBreakEnabled: false, focusesBeforeLongBreak: 2)))
        var phases: [Phase] = []
        for i in 0..<6 {
            s = reduce(s, .advance(autoStart: false), at: Double(i))
            phases.append(s.phase)
        }
        XCTAssertFalse(phases.contains(.longBreak))
    }

    func testSettingsRangesAreEnforced() {
        let p = PomodoroSettings(focusMinutes: 500, shortBreakMinutes: 0, longBreakMinutes: 200, focusesBeforeLongBreak: 50, totalSessions: 99)
        XCTAssertEqual(p.focusMinutes, 180)
        XCTAssertEqual(p.shortBreakMinutes, 1)
        XCTAssertEqual(p.longBreakMinutes, 90)
        XCTAssertEqual(p.focusesBeforeLongBreak, 10)
        XCTAssertEqual(p.totalSessions, 20)
    }

    func testExtendAddsTimeWithoutBreakingTheCycle() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        s = reduce(s, .start, at: 0)
        XCTAssertTrue(s.isFinished(at: at(1500)))
        s = reduce(s, .extend(5 * 60), at: 1500)
        XCTAssertFalse(s.isFinished(at: at(1500)))
        XCTAssertEqual(s.remaining(at: at(1500)), 300)
        XCTAssertEqual(s.endDate, at(1800))
        s = reduce(s, .advance(autoStart: false), at: 1800)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.completedFocusCount, 1)
    }

    func testStopEndsTheSession() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        s = reduce(s, .start, at: 0)
        s = reduce(s, .stop, at: 600)
        XCTAssertTrue(s.isOver)
        XCTAssertEqual(s.accumulated, 600)
        // Plus aucune action sauf recommencer.
        XCTAssertEqual(reduce(s, .start, at: 700), s)
        let restarted = reduce(s, .restartCycle, at: 700)
        XCTAssertFalse(restarted.isOver)
        XCTAssertNotEqual(restarted.sessionID, s.sessionID)
    }

    // MARK: - Flowmodoro

    func testFlowmodoroRoundingAndLimits() {
        XCTAssertEqual(FlowmodoroSettings(rounding: .none).breakDuration(forFocus: 23 * 60), 23 * 60 / 5)
        XCTAssertEqual(FlowmodoroSettings(rounding: .minute).breakDuration(forFocus: 23 * 60), 5 * 60)
        XCTAssertEqual(FlowmodoroSettings(rounding: .fiveMinutes).breakDuration(forFocus: 60 * 60), 10 * 60)
        XCTAssertEqual(FlowmodoroSettings(rounding: .fiveMinutes).breakDuration(forFocus: 70 * 60), 15 * 60)
        // L'arrondi ne passe jamais sous le minimum.
        XCTAssertEqual(FlowmodoroSettings(minimumBreakMinutes: 2, rounding: .fiveMinutes).breakDuration(forFocus: 0), 5 * 60)
        XCTAssertEqual(FlowmodoroSettings(minimumBreakMinutes: 0, rounding: .minute).breakDuration(forFocus: 0), 0)
        // Sans limite haute.
        XCTAssertEqual(FlowmodoroSettings(maximumBreakMinutes: nil).breakDuration(forFocus: 5 * 3600), 60 * 60)
        XCTAssertEqual(FlowmodoroSettings().breakDuration(forFocus: 5 * 3600), 30 * 60)
    }

    func testFlowmodoroSettingsRoundTripKeepsOptionalLimits() throws {
        let settings = FlowmodoroSettings(maximumBreakMinutes: nil, rounding: .fiveMinutes, longFocusReminderMinutes: nil)
        let decoded = try JSONDecoder().decode(FlowmodoroSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(decoded, settings)
    }

    // MARK: - Compatibilité

    func testOldSnapshotStillDecodes() throws {
        let json = #"{"mode":"pomodoro","phase":"shortBreak","plannedDuration":300,"accumulated":0,"completedFocusCount":1,"updatedAt":0,"updatedBy":"A"}"#
        let s = try JSONDecoder().decode(TimerSnapshot.self, from: Data(json.utf8))
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.config.mode, .pomodoro)
        XCTAssertFalse(s.isOver)
        XCTAssertTrue(s.routineItems.isEmpty)
    }

    func testSnapshotWithConfigRoundTrips() throws {
        var config = SessionConfig(mode: .flowmodoro, title: "Deep work", intention: "Chapitre 2", tag: .work, templateID: UUID())
        config.flowmodoro.breakRatio = 4
        let s = TimerEngine.initialSnapshot(config: config)
        let decoded = try JSONDecoder().decode(TimerSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded, s)
    }

    // MARK: - Historique

    func testHistoryRecordsSessionAndSegments() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(totalSessions: 1), intention: "Lire"))
        let started = reduce(s, .start, at: 0)
        var events = HistoryLog.events(from: s, to: started, action: .start, now: at(0))
        XCTAssertEqual(events, [.sessionStarted(id: s.sessionID, config: s.config, at: at(0))])
        s = started

        let paused = reduce(s, .pause, at: 300)
        XCTAssertTrue(HistoryLog.events(from: s, to: paused, action: .pause, now: at(300)).isEmpty)
        let resumed = reduce(paused, .start, at: 400)
        let done = reduce(resumed, .advance(autoStart: false), at: 1600)
        events = HistoryLog.events(from: resumed, to: done, action: .advance(autoStart: false), now: at(1600))
        XCTAssertEqual(events.count, 2)
        guard case let .segment(segment) = events[0] else { return XCTFail() }
        XCTAssertEqual(segment.phase, .focus)
        XCTAssertEqual(segment.startedAt, at(0))
        XCTAssertEqual(segment.duration, 1500, "Le temps figé ne compte pas")
        XCTAssertFalse(segment.skipped)
        XCTAssertEqual(events[1], .sessionEnded(id: s.sessionID, at: at(1600), completed: true))
    }

    func testSkippedBreakIsRecordedAsSkipped() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(autoStartBreak: false)))
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: false), at: 1500)
        let skipped = reduce(s, .skip(autoStart: false), at: 1510)
        let events = HistoryLog.events(from: s, to: skipped, action: .skip(autoStart: false), now: at(1510))
        guard case let .segment(segment) = events.first else { return XCTFail() }
        XCTAssertEqual(segment.phase, .shortBreak)
        XCTAssertTrue(segment.skipped)
        XCTAssertEqual(segment.duration, 0)
    }

    func testFocusCutShortIsMarkedSkipped() {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        s = reduce(s, .start, at: 0)
        let next = reduce(s, .skip(autoStart: false), at: 600)
        guard case let .segment(segment) = HistoryLog.events(from: s, to: next, action: .skip(autoStart: false), now: at(600)).first else { return XCTFail() }
        XCTAssertTrue(segment.skipped)
        XCTAssertEqual(segment.duration, 600)
    }

    @MainActor
    func testHistoryStoreWritesSwiftData() throws {
        let container = TimeezDatabase.makeContainer(inMemory: true)
        let history = HistoryStore(context: container.mainContext)
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        store.recorder = history

        var config = SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(totalSessions: 1), title: "Révisions", tag: .study)
        config.intention = "Chapitre 3"
        store.begin(config, now: t0)
        store.send(.advance(autoStart: true), now: at(1500))
        XCTAssertTrue(store.snapshot.isOver)

        let sessions = try container.mainContext.fetch(FetchDescriptor<SessionRecord>())
        XCTAssertEqual(sessions.count, 1)
        let session = try XCTUnwrap(sessions.first)
        XCTAssertEqual(session.title, "Révisions")
        XCTAssertEqual(session.intention, "Chapitre 3")
        XCTAssertEqual(session.tag, .study)
        XCTAssertEqual(session.endedAt, at(1500))
        XCTAssertEqual(session.focusDuration, 1500)
        XCTAssertEqual(session.config?.pomodoro.totalSessions, 1, "Copie figée des réglages")

        // Intention modifiable après coup.
        store.updateSessionDetails(intention: "Chapitre 4", tag: .work)
        XCTAssertEqual(session.intention, "Chapitre 4")
        XCTAssertEqual(session.tag, .work)
    }

    @MainActor
    func testSeederProvidesDefaultTemplatesOnce() throws {
        let container = TimeezDatabase.makeContainer(inMemory: true)
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        LibrarySeeder.seedIfNeeded(container.mainContext, defaults: defaults)
        LibrarySeeder.seedIfNeeded(container.mainContext, defaults: defaults)
        let templates = try container.mainContext.fetch(FetchDescriptor<TemplateRecord>(sortBy: [SortDescriptor(\.sortIndex)]))
        XCTAssertEqual(templates.map(\.name), ["Deep work", "Révisions", "Mails"])
        XCTAssertEqual(templates[0].mode, .flowmodoro)
        XCTAssertEqual(templates[1].pomodoro.totalSessions, 4)
        XCTAssertEqual(templates[2].pomodoro.focusMinutes, 15)
        let routines = try container.mainContext.fetch(FetchDescriptor<RoutineRecord>(sortBy: [SortDescriptor(\.sortIndex)]))
        XCTAssertEqual(routines.map(\.name), ["Routine du matin", "Shutdown du soir"])
    }

    @MainActor
    func testSeederAddsEveningRoutineToExistingLibraryOnce() throws {
        let container = TimeezDatabase.makeContainer(inMemory: true)
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        // Installation existante : déjà initialisée avant l'ajout de la routine du soir.
        defaults.set(true, forKey: "timeez.library.seeded.v1")
        container.mainContext.insert(RoutineRecord(name: "Ma routine"))
        LibrarySeeder.seedIfNeeded(container.mainContext, defaults: defaults)
        LibrarySeeder.seedIfNeeded(container.mainContext, defaults: defaults)
        let routines = try container.mainContext.fetch(FetchDescriptor<RoutineRecord>(sortBy: [SortDescriptor(\.sortIndex)]))
        XCTAssertEqual(routines.map(\.name), ["Ma routine", "Shutdown du soir"])
        let evening = routines[1]
        XCTAssertEqual(evening.steps.count, 7)
        XCTAssertEqual(evening.schedule?.hour, 22)
        XCTAssertEqual(evening.schedule?.minute, 45)
        XCTAssertEqual(evening.plan.plannedDuration, 59 * 60)
    }

    // MARK: - Pauses

    func testBreakTrackerResetsAfterRealBreakOrIdleGap() {
        var tracker = BreakTracker()
        let id = UUID()
        func segment(_ phase: Phase, _ start: TimeInterval, _ duration: TimeInterval, skipped: Bool = false) -> SegmentEvent {
            SegmentEvent(sessionID: id, phase: phase, title: "", stepID: nil, startedAt: at(start), endedAt: at(start + duration), duration: duration, planned: nil, skipped: skipped)
        }
        tracker.observe(segment(.focus, 0, 3000))
        tracker.observe(segment(.shortBreak, 3000, 60, skipped: true))
        // Pause sautée : la période continue.
        XCTAssertEqual(tracker.noBreakSince(focusStart: at(3100)), at(0))
        XCTAssertEqual(tracker.timeWithoutBreak(focusStart: at(3100), now: at(7200)), 7200)
        // Une petite pause Pomodoro de 5 min ne suffit pas…
        tracker.observe(segment(.shortBreak, 3100, 300))
        XCTAssertEqual(tracker.noBreakSince(focusStart: at(3500)), at(0))
        // … une vraie pause de 10 min, si : on repart de zéro.
        tracker.observe(segment(.shortBreak, 3100, 600))
        XCTAssertEqual(tracker.noBreakSince(focusStart: at(3500)), at(3500))
        // Une absence de 15 min compte comme une pause.
        tracker.observe(segment(.focus, 3500, 1000))
        XCTAssertEqual(tracker.noBreakSince(focusStart: at(4500 + 20 * 60)), at(4500 + 20 * 60))
    }
}
