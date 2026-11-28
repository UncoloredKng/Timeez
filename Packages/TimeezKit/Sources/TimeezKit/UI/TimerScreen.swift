import SwiftUI

/// Écran principal, partagé entre iPhone, iPad, Mac et Apple Watch.
public struct TimerScreen: View {
    @Bindable var store: TimerStore
    @State private var showingSettings = false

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
            SettingsScreen(store: store)
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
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
                    Text(snapshot.phase.title)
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
                SecondaryButton(symbol: "forward.end.fill") { store.send(.advance(autoStart: false)) }
            }
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topLeading) {
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Réglages")
            .ignoresSafeArea()
        }
        #else
        VStack(spacing: 32) {
            header
            Spacer(minLength: 0)
            ZStack {
                ProgressRing(progress: snapshot.progress(at: now), color: accent, lineWidth: 14)
                VStack(spacing: 10) {
                    Label(snapshot.phase.title, systemImage: snapshot.phase.symbol)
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
                        CycleDots(completed: cycleProgress(snapshot), total: store.preferences.pomodoro.focusesBeforeLongBreak, color: accent)
                    }
                }
            }
            .frame(maxWidth: 340, maxHeight: 340)
            .padding(.horizontal, 24)
            Spacer(minLength: 0)
            HStack(spacing: 28) {
                SecondaryButton(symbol: "arrow.counterclockwise") { store.send(.reset) }
                    .help("Recommencer la phase")
                PrimaryButton(label: primaryLabel(snapshot, finished: finished), symbol: primarySymbol(snapshot, finished: finished), color: accent) {
                    store.primaryAction()
                }
                .keyboardShortcut(.space, modifiers: [])
                SecondaryButton(symbol: "forward.end.fill") { store.send(.advance(autoStart: false)) }
                    .help("Passer à la phase suivante")
            }
            .padding(.bottom, 24)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }

    #if !os(watchOS)
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Timeez")
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(store.snapshot.mode.title)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            SyncBadge(status: store.syncStatus)
            Button {
                showingSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(Theme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Réglages")
        }
    }
    #endif

    private func cycleProgress(_ snapshot: TimerSnapshot) -> Int {
        let total = store.preferences.pomodoro.focusesBeforeLongBreak
        return snapshot.phase == .longBreak ? total : snapshot.completedFocusCount % total
    }

    private func timeText(_ snapshot: TimerSnapshot, now: Date) -> String {
        if let remaining = snapshot.remaining(at: now) {
            return formatDuration(remaining)
        }
        return formatDuration(snapshot.elapsed(at: now), countingUp: true)
    }

    private func primaryLabel(_ snapshot: TimerSnapshot, finished: Bool) -> LocalizedStringKey {
        if finished { return snapshot.phase == .focus ? "Pause" : "Focus" }
        if isFlowFocus(snapshot), snapshot.isRunning { return "Pause" }
        if snapshot.isRunning { return "Pause" }
        return snapshot.isPaused ? "Reprendre" : "Démarrer"
    }

    /// Focus Flowmodoro : « Pause » lance la pause calculée au lieu de figer le timer.
    private func isFlowFocus(_ snapshot: TimerSnapshot) -> Bool {
        snapshot.mode == .flowmodoro && snapshot.phase == .focus
    }

    private func primarySymbol(_ snapshot: TimerSnapshot, finished: Bool) -> String {
        if finished { return "arrow.right" }
        if isFlowFocus(snapshot), snapshot.isRunning { return "cup.and.saucer.fill" }
        return snapshot.isRunning ? "pause.fill" : "play.fill"
    }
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
        case .idle, .upToDate: "checkmark.icloud"
        case .syncing: "arrow.triangle.2.circlepath.icloud"
        case .accountUnavailable, .disabled: "icloud.slash"
        case .error: "exclamationmark.icloud"
        }
    }

    private var label: String {
        switch status {
        case .idle, .upToDate: String(localized: "Synchronisé")
        case .syncing: String(localized: "Synchronisation…")
        case .accountUnavailable: String(localized: "iCloud indisponible")
        case .disabled: String(localized: "Synchro iCloud désactivée")
        case let .error(message): message
        }
    }
}

#Preview {
    TimerScreen(store: TimerStore(notifier: nil))
}
