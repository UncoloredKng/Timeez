import SwiftUI
import SwiftData

enum RoutineFormat {
    static func summary(_ routine: RoutineRecord) -> String {
        summary(steps: routine.steps)
    }

    static func summary(steps: [RoutineStep]) -> String {
        let duration = RoutinePlan(steps: steps).plannedDuration
        return String(localized: "\(steps.count) étapes · \(formatMinutes(duration))")
    }
}

/// Exécution d'une routine : étape en cours, temps restant, étape suivante, heure de fin estimée.
struct RoutineRunView: View {
    var store: TimerStore
    var now: Date

    var body: some View {
        #if os(watchOS)
        watchBody
        #else
        phoneBody
        #endif
    }

    #if os(watchOS)
    private var watchBody: some View {
        let s = store.snapshot
        let item = s.currentItem
        let accent = Theme.accent(for: s.phase)
        let finished = s.isFinished(at: now)
        return VStack(spacing: 4) {
            Text(item?.title ?? "")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(accent)
                .lineLimit(1)
            Text(timeText(s))
                .font(Theme.timeFont(size: 34))
                .foregroundStyle(Theme.textPrimary)
            if let next = s.nextItem {
                Text("Ensuite : \(next.title)")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            HStack(spacing: 8) {
                SecondaryButton(symbol: "forward.end.fill") { store.send(.skip(autoStart: s.isRunning)) }
                PrimaryButton(label: primaryLabel(s, finished: finished), symbol: primarySymbol(s, finished: finished), color: accent, compact: true) {
                    primary(s, finished: finished)
                }
                SecondaryButton(symbol: "arrow.uturn.down") { store.send(.postpone) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    #endif

    private func primary(_ s: TimerSnapshot, finished: Bool) {
        if s.isRunning || finished {
            if s.plannedDuration == nil || finished || s.currentItem?.endsAutomatically == false {
                store.send(.advance(autoStart: true))
            } else {
                store.send(.pause)
            }
        } else {
            store.send(.start)
        }
    }

    private var phoneBody: some View {
        let s = store.snapshot
        let item = s.currentItem
        let accent = Theme.accent(for: s.phase)
        return VStack(spacing: 18) {
            HStack {
                Text(s.config.title)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("\(min(s.itemIndex + 1, s.routineItems.count))/\(s.routineItems.count)")
                    .font(.system(.subheadline, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            ProgressView(value: Double(s.itemIndex), total: Double(max(1, s.routineItems.count)))
                .tint(accent)
            Spacer(minLength: 0)
            ZStack {
                ProgressRing(progress: s.progress(at: now), color: accent, lineWidth: 12)
                VStack(spacing: 8) {
                    Image(systemName: item?.symbol ?? "checkmark.circle")
                        .font(.system(size: 30))
                        .foregroundStyle(accent)
                    Text(item?.title ?? "")
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Text(timeText(s))
                        .font(Theme.timeFont(size: 56))
                        .foregroundStyle(Theme.textPrimary)
                    if s.plannedDuration == nil {
                        Text(item?.phase == .focus ? "Touche Pause quand tu décroches" : "Coche quand c'est fait")
                            .font(.system(.caption, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .frame(maxWidth: 320, maxHeight: 320)
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                if let next = s.nextItem {
                    Label("Ensuite : \(next.title)", systemImage: next.symbol)
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    Text("Dernière étape")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                HStack(spacing: 12) {
                    if let end = s.estimatedEnd(at: now) {
                        Label("Fin vers \(end.formatted(date: .omitted, time: .shortened))", systemImage: "clock")
                    }
                    if s.sessionStartedAt != nil {
                        Text(deltaText(s.scheduleDelta(at: now)))
                    }
                }
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
            }
            controls(s)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func controls(_ s: TimerSnapshot) -> some View {
        let accent = Theme.accent(for: s.phase)
        let finished = s.isFinished(at: now)
        VStack(spacing: 14) {
            HStack(spacing: 22) {
                SecondaryButton(symbol: "forward.end.fill") { store.send(.skip(autoStart: s.isRunning)) }
                    .accessibilityLabel("Passer")
                PrimaryButton(label: primaryLabel(s, finished: finished), symbol: primarySymbol(s, finished: finished), color: accent) {
                    primary(s, finished: finished)
                }
                SecondaryButton(symbol: "arrow.uturn.down") { store.send(.postpone) }
                    .accessibilityLabel("Reporter en fin de routine")
                    .disabled(s.nextItem == nil)
                    .opacity(s.nextItem == nil ? 0.4 : 1)
            }
            #if !os(watchOS)
            HStack(spacing: 12) {
                if s.plannedDuration != nil {
                    Button { store.send(.extend(60)) } label: { Label("+1 min", systemImage: "plus").modifier(ExtraButtonStyle()) }
                        .buttonStyle(.plain)
                }
                if s.isRunning, s.plannedDuration != nil, s.currentItem?.endsAutomatically == true {
                    Button { store.send(.advance(autoStart: true)) } label: { Label("Terminer", systemImage: "checkmark").modifier(ExtraButtonStyle()) }
                        .buttonStyle(.plain)
                }
                if s.sessionStartedAt != nil {
                    Button { store.send(.stop) } label: { Label("Arrêter", systemImage: "stop.fill").modifier(ExtraButtonStyle()) }
                        .buttonStyle(.plain)
                }
            }
            #endif
        }
        .padding(.bottom, 8)
    }

    private func primaryLabel(_ s: TimerSnapshot, finished: Bool) -> LocalizedStringKey {
        if !s.isRunning && !finished { return s.isPaused ? "Reprendre" : "Démarrer" }
        if s.plannedDuration == nil || finished || s.currentItem?.endsAutomatically == false {
            return s.phase == .focus ? "Pause" : "Terminer"
        }
        return "Pause"
    }

    private func primarySymbol(_ s: TimerSnapshot, finished: Bool) -> String {
        if !s.isRunning && !finished { return "play.fill" }
        if s.plannedDuration == nil || finished || s.currentItem?.endsAutomatically == false {
            return s.phase == .focus ? "cup.and.saucer.fill" : "checkmark"
        }
        return "pause.fill"
    }

    private func timeText(_ s: TimerSnapshot) -> String {
        if let remaining = s.remaining(at: now) { return formatDuration(remaining) }
        return formatDuration(s.elapsed(at: now), countingUp: true)
    }
}

/// « 3 min d'avance », « 2 min de retard », « Pile à l'heure ».
func deltaText(_ delta: TimeInterval) -> String {
    let minutes = Int((abs(delta) / 60).rounded())
    if minutes == 0 { return String(localized: "Pile à l'heure") }
    return delta > 0 ? String(localized: "\(minutes) min d'avance") : String(localized: "\(minutes) min de retard")
}

