import SwiftUI

/// Écran du timer, partagé entre iPhone, iPad, Mac et Apple Watch.
public struct TimerScreen: View {
    @Bindable var store: TimerStore
    @State private var showingSettings = false
    @State private var editingDetails = false
    @State private var savingTemplate: IdentifiedDraft?
    #if os(iOS)
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif

    public init(store: TimerStore) {
        self.store = store
    }

    public var body: some View {
        // TimelineView redessine chaque seconde à partir des horodatages :
        // aucun compteur n'est stocké, l'affichage est toujours exact.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .background(Theme.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.4), value: store.snapshot.phase)
        .sheet(isPresented: $showingSettings) {
            #if os(watchOS)
            WatchSessionOptions(store: store)
            #else
            SettingsScreen(store: store)
            #endif
        }
        .sheet(isPresented: $editingDetails) {
            SessionDetailsSheet(intention: store.snapshot.config.intention, tag: store.snapshot.config.tag) { intention, tag in
                store.updateSessionDetails(intention: intention, tag: tag)
            }
        }
        .sheet(item: $savingTemplate) { item in
            TemplateEditorView(record: nil, draft: item.draft)
        }
        #if os(iOS)
        // Paysage autorisé seulement ici, pendant une session.
        .onAppear { OrientationPolicy.allowsLandscape = sessionInProgress }
        .onChange(of: sessionInProgress) { _, inProgress in OrientationPolicy.allowsLandscape = inProgress }
        .onDisappear { OrientationPolicy.allowsLandscape = false }
        #endif
    }

    /// Une session a commencé et n'est pas terminée.
    private var sessionInProgress: Bool {
        !store.snapshot.isOver && store.snapshot.sessionStartedAt != nil
    }

    #if os(iOS)
    /// iPhone tourné à l'horizontale (hauteur compacte).
    private var isLandscapePhone: Bool {
        verticalSizeClass == .compact
    }
    #endif

    @ViewBuilder
    private func content(now: Date) -> some View {
        #if os(iOS)
        if isLandscapePhone, !store.snapshot.isOver {
            LandscapeTimerView(store: store, now: now)
        } else {
            portraitContent(now: now)
        }
        #else
        portraitContent(now: now)
        #endif
    }

    @ViewBuilder
    private func portraitContent(now: Date) -> some View {
        let snapshot = store.snapshot
        if snapshot.isOver {
            SessionEndView(store: store) { savingTemplate = IdentifiedDraft(draft: TemplateDraft(config: snapshot.config)) }
        } else if snapshot.mode == .routine {
            RoutineRunView(store: store, now: now)
        } else {
            timer(now: now)
        }
    }

    @ViewBuilder
    private func timer(now: Date) -> some View {
        let snapshot = store.snapshot
        let accent = Theme.accent(for: snapshot.phase)
        let finished = snapshot.isFinished(at: now)

        #if os(watchOS)
        VStack(spacing: 6) {
            ZStack {
                ProgressRing(progress: snapshot.progress(at: now), color: accent, lineWidth: 7)
                VStack(spacing: 0) {
                    Text(timeText(snapshot, now: now))
                        .font(Theme.timeFont(size: 30))
                        .foregroundStyle(Theme.textPrimary)
                    Text(phaseTitle(snapshot))
                        .font(.caption2)
                        .foregroundStyle(accent)
                    if let earned = store.earnedBreak(at: now) {
                        Text("Pause \(formatDuration(earned))")
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            HStack(spacing: 8) {
                SecondaryButton(symbol: "arrow.counterclockwise") { store.send(.reset) }
                PrimaryButton(label: primaryLabel(snapshot, finished: finished), symbol: primarySymbol(snapshot, finished: finished), color: accent, compact: true) {
                    store.primaryAction()
                }
                SecondaryButton(symbol: "forward.end.fill") { store.send(.skip(autoStart: false)) }
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingSettings = true } label: { Image(systemName: "ellipsis") }
            }
        }
        #else
        VStack(spacing: 24) {
            header
            Spacer(minLength: 0)
            ZStack {
                ProgressRing(progress: snapshot.progress(at: now), color: accent, lineWidth: 14)
                VStack(spacing: 10) {
                    Label(phaseTitle(snapshot), systemImage: snapshot.phase.symbol)
                        .font(.system(.headline, design: .rounded))
                        .foregroundStyle(accent)
                    Text(timeText(snapshot, now: now))
                        .font(Theme.timeFont(size: 72))
                        .foregroundStyle(Theme.textPrimary)
                        .contentTransition(.numericText(countsDown: snapshot.plannedDuration != nil))
                    if let earned = store.earnedBreak(at: now) {
                        Text("Pause gagnée : \(formatDuration(earned))")
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    } else if snapshot.mode == .pomodoro {
                        CycleDots(completed: cycleProgress(snapshot), total: cycleLength(snapshot), color: accent)
                        if let total = snapshot.config.pomodoro.totalSessions {
                            Text("Session \(min(snapshot.completedFocusCount + (snapshot.phase == .focus ? 1 : 0), total)) sur \(total)")
                                .font(.system(.caption, design: .rounded))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            .frame(maxWidth: 340, maxHeight: 340)
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
            WellbeingBanner(store: store, now: now)
            HStack(spacing: 28) {
                SecondaryButton(symbol: "arrow.counterclockwise") { store.send(.reset) }
                    .help("Recommencer la phase")
                PrimaryButton(label: primaryLabel(snapshot, finished: finished), symbol: primarySymbol(snapshot, finished: finished), color: accent) {
                    store.primaryAction()
                }
                .keyboardShortcut(.space, modifiers: [])
                SecondaryButton(symbol: "forward.end.fill") { store.send(.skip(autoStart: false)) }
                    .help("Passer à la phase suivante")
            }
            SessionExtrasRow(store: store)
                .padding(.bottom, 12)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }

    #if !os(watchOS)
    private var header: some View {
        let config = store.snapshot.config
        return HStack(alignment: .top) {
            Button {
                editingDetails = true
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(config.title.isEmpty ? String(localized: "Timeez") : config.title)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 6) {
                        if let tag = config.tag {
                            TagChip(tag: tag)
                        }
                        Text(config.intention.isEmpty ? String(localized: "Ajouter une intention") : config.intention)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(config.intention.isEmpty ? Theme.textSecondary.opacity(0.7) : Theme.textSecondary)
                            .lineLimit(1)
                        Image(systemName: "pencil").font(.caption2).foregroundStyle(Theme.textSecondary.opacity(0.7))
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            SyncBadge(status: store.syncStatus)
        }
    }
    #endif

    private func cycleLength(_ snapshot: TimerSnapshot) -> Int {
        let p = snapshot.config.pomodoro
        return p.longBreakEnabled ? p.focusesBeforeLongBreak : min(p.totalSessions ?? 4, 10)
    }

    private func cycleProgress(_ snapshot: TimerSnapshot) -> Int {
        let total = cycleLength(snapshot)
        if snapshot.phase == .longBreak { return total }
        return snapshot.completedFocusCount % total
    }

    private func phaseTitle(_ snapshot: TimerSnapshot) -> LocalizedStringKey {
        if snapshot.mode == .flowmodoro, snapshot.phase.isBreak { return "Pause" }
        return snapshot.phase.title
    }

    private func timeText(_ snapshot: TimerSnapshot, now: Date) -> String {
        if let remaining = snapshot.remaining(at: now) {
            return formatDuration(remaining)
        }
        return formatDuration(snapshot.elapsed(at: now), countingUp: true)
    }

    private func primaryLabel(_ snapshot: TimerSnapshot, finished: Bool) -> LocalizedStringKey {
        if finished { return snapshot.phase == .focus ? "Pause" : "Focus" }
        if store.primaryEndsPhase { return "Pause" }
        if snapshot.isRunning { return "Pause" }
        return snapshot.isPaused ? "Reprendre" : "Démarrer"
    }

    private func primarySymbol(_ snapshot: TimerSnapshot, finished: Bool) -> String {
        if finished { return "arrow.right" }
        if store.primaryEndsPhase { return "cup.and.saucer.fill" }
        return snapshot.isRunning ? "pause.fill" : "play.fill"
    }
}

/// Brouillon identifiable pour `.sheet(item:)`.
struct IdentifiedDraft: Identifiable {
    let id = UUID()
    var draft: TemplateDraft
}

// MARK: - Composants

struct ProgressRing: View {
    var progress: Double
    var color: Color
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: progress)
        }
        .padding(lineWidth / 2)
    }
}

struct CycleDots: View {
    var completed: Int
    var total: Int
    var color: Color

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<total, id: \.self) { index in
                Circle()
                    .fill(index < completed ? color : Theme.track)
                    .frame(width: 8, height: 8)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(completed) focus sur \(total)")
    }
}

struct PrimaryButton: View {
    var label: LocalizedStringKey
    var symbol: String
    var color: Color
    var compact = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            if compact {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                    .frame(width: 48, height: 48)
            } else {
                Label(label, systemImage: symbol)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 16)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(color, in: Capsule())
        .shadow(color: color.opacity(0.35), radius: 12, y: 6)
        .accessibilityLabel(Text(label))
    }
}

struct SecondaryButton: View {
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(Theme.textSecondary)
                .background(Theme.surface, in: Circle())
        }
        .buttonStyle(.plain)
    }
}

struct SyncBadge: View {
    var status: SyncStatus

    var body: some View {
        Image(systemName: symbol)
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityLabel(label)
    }

    private var symbol: String {
        switch status {
        case .idle: "applewatch"
        case .upToDate: "applewatch.radiowaves.left.and.right"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .accountUnavailable, .disabled: "icloud.slash"
        case .error: "exclamationmark.icloud"
        }
    }

    private var label: String {
        switch status {
        case .idle: String(localized: "Montre hors de portée")
        case .upToDate: String(localized: "Synchronisé avec la montre")
        case .syncing: String(localized: "Synchronisation…")
        case .accountUnavailable: String(localized: "iCloud indisponible")
        case .disabled: String(localized: "Synchro iCloud désactivée")
        case let .error(message): message
        }
    }
}


#if os(watchOS)
/// Options de session sur la montre : prolonger, arrêter.
struct WatchSessionOptions: View {
    var store: TimerStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if store.snapshot.plannedDuration != nil {
                Button("+1 min") { store.send(.extend(60)); dismiss() }
                Button("+5 min") { store.send(.extend(300)); dismiss() }
                Button("+10 min") { store.send(.extend(600)); dismiss() }
            }
            Button("Arrêter la session", role: .destructive) { store.send(.stop); dismiss() }
        }
    }
}
#endif
