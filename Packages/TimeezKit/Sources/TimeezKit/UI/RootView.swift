import SwiftUI
import SwiftData

/// Ce que l'app partage entre ses écrans : le timer, la base locale et l'historique.
@MainActor
public final class AppModel {
    public let store: TimerStore
    public let container: ModelContainer
    public let history: HistoryStore

    public init(store: TimerStore, container: ModelContainer = TimeezDatabase.makeContainer()) {
        self.store = store
        self.container = container
        self.history = HistoryStore(context: container.mainContext)
        store.recorder = history
        #if canImport(UserNotifications)
        NotificationRouter.shared.install()
        #endif
        LibrarySeeder.seedIfNeeded(container.mainContext)
        RoutineReminders.reschedule(container.mainContext)
        #if canImport(WatchConnectivity)
        connectCompanion()
        #endif
        connectWidgets()
    }

    /// Widgets (App Group) et Live Activity suivent l'état du timer.
    private func connectWidgets() {
        let publish: (TimerSnapshot) -> Void = { snapshot in
            WidgetBridge.save(WidgetTimerState(snapshot))
            #if canImport(ActivityKit) && os(iOS)
            LiveActivityController.shared.update(for: snapshot)
            #endif
        }
        store.commitObservers.append(publish)
        publish(store.snapshot)
    }

    #if canImport(WatchConnectivity)
    private var libraryObserver: NSObjectProtocol?

    /// Relie la synchro iPhone ↔ montre à la base locale : bibliothèque et historique.
    private func connectCompanion() {
        let link = CompanionLink.shared
        let context = container.mainContext
        let store = self.store
        link.snapshotProvider = { store.snapshot }
        link.onLibrary = { library in
            if library.applyIfNewer(to: context) {
                RoutineReminders.reschedule(context)
            }
        }
        #if os(iOS)
        // L'iPhone fait référence : sa bibliothèque est envoyée à la montre.
        link.libraryProvider = {
            if LibrarySnapshot.localStamp == .distantPast { LibrarySnapshot.markChanged() }
            return LibrarySnapshot.current(context)
        }
        link.onSession = { transfer in transfer.merge(into: context) }
        #else
        link.libraryProvider = { LibrarySnapshot.current(context) }
        // La montre envoie son historique à l'iPhone (pour le Bilan).
        history.onSessionChanged = { session in link.pushSession(SessionTransfer(session)) }
        #endif
        libraryObserver = NotificationCenter.default.addObserver(forName: .timeezLibraryChanged, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { link.pushLibrary(LibrarySnapshot.current(context)) }
        }
        #if os(iOS)
        if let library = link.libraryProvider?() { link.pushLibrary(library) }
        #endif
        // Activation dès le lancement, même en arrière-plan (sans interface) : l'app réveillée
        // par l'autre appareil reçoit ainsi l'état et met à jour ses notifications programmées.
        link.start()
    }
    #endif
}

public enum RootTab: Hashable {
    case home, timer, stats, settings
}

#if !os(watchOS)
/// Navigation iPhone / iPad / Mac : Accueil, Timer, Bilan, Réglages.
public struct RootView: View {
    let model: AppModel
    @State private var tab: RootTab

    public init(model: AppModel) {
        self.model = model
        // Une session en cours ? On ouvre directement le timer.
        let s = model.store.snapshot
        _tab = State(initialValue: (!s.isOver && s.sessionStartedAt != nil) ? .timer : .home)
    }

    public var body: some View {
        TabView(selection: $tab) {
            HomeView(store: model.store) { tab = .timer }
                .tabItem { Label("Accueil", systemImage: "house") }
                .tag(RootTab.home)
            TimerScreen(store: model.store)
                .tabItem { Label("Timer", systemImage: "timer") }
                .tag(RootTab.timer)
            StatsView(store: model.store)
                .tabItem { Label("Bilan", systemImage: "chart.bar") }
                .tag(RootTab.stats)
            SettingsScreen(store: model.store, showsDoneButton: false)
                .tabItem { Label("Réglages", systemImage: "gearshape") }
                .tag(RootTab.settings)
        }
        .tint(Theme.focus)
        .modelContainer(model.container)
        .onReceive(NotificationCenter.default.publisher(for: .timeezStartRoutine)) { note in
            guard let id = note.object as? UUID else { return }
            startRoutine(id)
        }
        .onAppear {
            if let id = NotificationRouter.shared.pendingRoutineID { startRoutine(id) }
        }
        .modifier(FocusCheckModifier(store: model.store) { tab = .timer })
    }

    /// Lancement depuis l'action « Démarrer » d'un rappel de routine.
    private func startRoutine(_ id: UUID) {
        NotificationRouter.shared.pendingRoutineID = nil
        let context = model.container.mainContext
        let descriptor = FetchDescriptor<RoutineRecord>(predicate: #Predicate { $0.id == id })
        guard let routine = try? context.fetch(descriptor).first else { return }
        model.store.begin(routine.config())
        tab = .timer
    }
}
#endif

#if os(watchOS)
/// Apple Watch : templates favoris → écran du timer.
public struct WatchRootView: View {
    let model: AppModel
    @State private var showingTimer: Bool

    public init(model: AppModel) {
        self.model = model
        let s = model.store.snapshot
        _showingTimer = State(initialValue: !s.isOver && s.sessionStartedAt != nil)
    }

    public var body: some View {
        NavigationStack {
            WatchHomeList(store: model.store) { showingTimer = true }
                .navigationDestination(isPresented: $showingTimer) {
                    TimerScreen(store: model.store)
                }
        }
        .tint(Theme.focus)
        .modelContainer(model.container)
        .modifier(FocusCheckModifier(store: model.store) { showingTimer = true })
    }
}

struct WatchHomeList: View {
    var store: TimerStore
    var onStart: () -> Void
    @Query(filter: #Predicate<TemplateRecord> { $0.isFavorite }, sort: \TemplateRecord.sortIndex) private var favorites: [TemplateRecord]
    @Query(sort: \RoutineRecord.sortIndex) private var routines: [RoutineRecord]

    var body: some View {
        List {
            if !store.snapshot.isOver, store.snapshot.sessionStartedAt != nil {
                Button(action: onStart) {
                    Label("En cours", systemImage: "waveform")
                        .foregroundStyle(Theme.accent(for: store.snapshot.phase))
                }
            }
            Section("Favoris") {
                ForEach(favorites) { template in
                    Button {
                        store.begin(template.config())
                        onStart()
                    } label: {
                        HStack {
                            Image(systemName: template.symbol).foregroundStyle(Theme.color(hex: template.colorHex))
                            VStack(alignment: .leading) {
                                Text(template.name)
                                Text(template.summary).font(.caption2).foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }
            }
            Section("Lancement rapide") {
                Button { store.beginQuick(mode: .pomodoro); onStart() } label: { Label("Pomodoro", systemImage: "timer") }
                Button { store.beginQuick(mode: .flowmodoro); onStart() } label: { Label("Flowmodoro", systemImage: "water.waves") }
            }
            if !routines.isEmpty {
                Section("Routines") {
                    ForEach(routines) { routine in
                        Button {
                            store.begin(routine.config())
                            onStart()
                        } label: {
                            Label(routine.name, systemImage: routine.symbol)
                        }
                    }
                }
            }
            NavigationLink {
                SettingsScreen(store: store, showsDoneButton: false)
            } label: {
                Label("Réglages", systemImage: "gearshape")
            }
        }
        .navigationTitle("Timeez")
    }
}
#endif

public extension Notification.Name {
    /// Demande de lancement d'une routine (action « Démarrer » d'un rappel). `object` : l'identifiant.
    static let timeezStartRoutine = Notification.Name("timeez.startRoutine")
    /// Réponse au contrôle « Toujours concentré ? » depuis une notification. `object` : `true` = continuer.
    static let timeezFocusCheckAnswer = Notification.Name("timeez.focusCheckAnswer")
}

/// Contrôle « Toujours concentré ? » : question dans l'app, réponses venues des notifications,
/// vérification au retour sur l'app et au déverrouillage.
struct FocusCheckModifier: ViewModifier {
    @Bindable var store: TimerStore
    var onAsk: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .alert("Toujours concentré ?", isPresented: Binding(
                get: { store.asksFocusCheck },
                set: { if !$0 && store.asksFocusCheck { store.answerFocusCheck(keepGoing: true) } }
            )) {
                Button("Oui, je continue") { store.answerFocusCheck(keepGoing: true) }
                Button("Arrêter la session", role: .destructive) { store.answerFocusCheck(keepGoing: false) }
            } message: {
                Text("Ta session « \(store.snapshot.config.title) » tourne toujours.")
            }
            .onChange(of: store.asksFocusCheck) { _, asks in if asks { onAsk() } }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                // Ouverture depuis la réponse à une notification : la réponse passe avant
                // la vérification (sinon une réponse tardive arrêterait la session).
                if let answer = NotificationRouter.shared.pendingFocusAnswer {
                    NotificationRouter.shared.pendingFocusAnswer = nil
                    store.answerFocusCheckFromNotification(keepGoing: answer)
                }
                // Petit délai : la réponse à la notification qui a ouvert l'app arrive juste après.
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    store.evaluateFocusCheck()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .timeezFocusCheckAnswer)) { note in
                guard let keepGoing = note.object as? Bool else { return }
                NotificationRouter.shared.pendingFocusAnswer = nil
                store.answerFocusCheckFromNotification(keepGoing: keepGoing)
            }
            #if os(iOS)
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
                store.evaluateFocusCheck()
            }
            #endif
            .task {
                if let answer = NotificationRouter.shared.pendingFocusAnswer {
                    NotificationRouter.shared.pendingFocusAnswer = nil
                    store.answerFocusCheckFromNotification(keepGoing: answer)
                }
                // Tant que l'app est ouverte, on vérifie régulièrement (après un court délai,
                // le temps de recevoir une réponse de notification et l'état de l'autre appareil).
                try? await Task.sleep(for: .seconds(2))
                while !Task.isCancelled {
                    store.evaluateFocusCheck()
                    try? await Task.sleep(for: .seconds(20))
                }
            }
    }
}
