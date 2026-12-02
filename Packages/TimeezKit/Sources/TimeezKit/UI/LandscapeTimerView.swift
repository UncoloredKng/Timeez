#if os(iOS)
import SwiftUI
import UIKit

/// Orientations autorisées sur iPhone : portrait partout, paysage seulement sur l'écran
/// du timer pendant une session (l'iPad garde toutes les orientations).
@MainActor
public enum OrientationPolicy {
    /// Mis à jour par l'écran du timer.
    public static var allowsLandscape = false {
        didSet {
            guard oldValue != allowsLandscape else { return }
            apply()
        }
    }

    public static var supportedOrientations: UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }
        return allowsLandscape ? .allButUpsideDown : .portrait
    }

    private static func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            // En quittant le timer en paysage, on revient en portrait.
            if !allowsLandscape, UIDevice.current.userInterfaceIdiom == .phone {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
            }
        }
    }
}

/// Affichage choisi en paysage.
enum LandscapeLayout: String, CaseIterable {
    /// Le minuteur seul, en très gros.
    case timer
    /// Le minuteur à gauche, la suite (étapes, prochaine pause, intention) à droite.
    case split
}

/// Timer en paysage (iPhone tourné) : moins d'éléments, chiffres en grand,
/// écran maintenu allumé, comme un réveil de bureau.
struct LandscapeTimerView: View {
    @Bindable var store: TimerStore
    var now: Date
    @AppStorage("timeez.landscapeLayout") private var layout: LandscapeLayout = .timer

    var body: some View {
        let s = store.snapshot
        let accent = Theme.accent(for: s.phase)
        HStack(spacing: 0) {
            timerColumn(s, accent: accent)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if layout == .split {
                Rectangle()
                    .fill(Theme.track)
                    .frame(width: 1)
                    .padding(.vertical, 28)
                LandscapeUpNext(store: store, now: now)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .topTrailing) { layoutPicker.padding(.top, 8).padding(.trailing, 4) }
        .padding(.horizontal, 12)
        .background(Theme.background.ignoresSafeArea())
        .animation(.easeInOut(duration: 0.3), value: layout)
        .statusBarHidden(true)
        .toolbar(.hidden, for: .tabBar)
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: - Minuteur

    private func timerColumn(_ s: TimerSnapshot, accent: Color) -> some View {
        GeometryReader { geo in
            let size = min(geo.size.height * 0.42, geo.size.width * (layout == .split ? 0.27 : 0.22))
            VStack(spacing: 10) {
                Spacer(minLength: 0)
                Label(phaseTitle(s), systemImage: s.mode == .routine ? (s.currentItem?.symbol ?? s.phase.symbol) : s.phase.symbol)
                    .font(.system(.title3, design: .rounded).weight(.semibold))
                    .foregroundStyle(accent)
                    .lineLimit(1)
                Text(timeText(s))
                    .font(Theme.timeFont(size: size))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .contentTransition(.numericText(countsDown: s.plannedDuration != nil))
                if s.plannedDuration != nil {
                    ProgressView(value: s.progress(at: now))
                        .tint(accent)
                        .frame(maxWidth: geo.size.width * 0.6)
                } else if let earned = store.earnedBreak(at: now) {
                    Text("Pause gagnée : \(formatDuration(earned))")
                        .font(.system(.subheadline, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                controls(s, accent: accent)
                    .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func controls(_ s: TimerSnapshot, accent: Color) -> some View {
        let finished = s.isFinished(at: now)
        return HStack(spacing: 20) {
            PrimaryButton(label: primaryLabel(s, finished: finished), symbol: primarySymbol(s, finished: finished), color: accent, compact: true) {
                primary(s, finished: finished)
            }
            SecondaryButton(symbol: "forward.end.fill") { store.send(.skip(autoStart: s.mode == .routine && s.isRunning)) }
                .accessibilityLabel("Passer")
        }
    }

    private var layoutPicker: some View {
        HStack(spacing: 2) {
            ForEach(LandscapeLayout.allCases, id: \.self) { option in
                Button {
                    layout = option
                } label: {
                    Image(systemName: option == .timer ? "rectangle" : "rectangle.split.2x1")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 36, height: 28)
                        .foregroundStyle(layout == option ? Theme.textPrimary : Theme.textSecondary.opacity(0.7))
                        .background(layout == option ? Theme.surface : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option == .timer ? Text("Minuteur seul") : Text("Minuteur et suite"))
            }
        }
        .padding(3)
        .background(Theme.track.opacity(0.6), in: Capsule())
    }

    // MARK: - Libellés et actions

    private func phaseTitle(_ s: TimerSnapshot) -> String {
        if s.mode == .routine, let item = s.currentItem { return item.title }
        if !s.config.title.isEmpty, s.phase == .focus { return s.config.title }
        return UpNext.title(of: s.phase, mode: s.mode)
    }

    private func timeText(_ s: TimerSnapshot) -> String {
        if let remaining = s.remaining(at: now) { return formatDuration(remaining) }
        return formatDuration(s.elapsed(at: now), countingUp: true)
    }

    /// Une étape de routine qui ne se termine pas seule se valide d'un tap, comme en portrait.
    private func endsStep(_ s: TimerSnapshot) -> Bool {
        s.mode == .routine && s.isRunning && s.currentItem?.endsAutomatically == false
    }

    private func primary(_ s: TimerSnapshot, finished: Bool) {
        if endsStep(s) {
            store.send(.advance(autoStart: true))
        } else {
            store.primaryAction()
        }
    }

    private func primaryLabel(_ s: TimerSnapshot, finished: Bool) -> LocalizedStringKey {
        if finished { return "Suivant" }
        if s.mode == .routine, endsStep(s) || store.primaryEndsPhase { return "Terminer" }
        if store.primaryEndsPhase || s.isRunning { return "Pause" }
        return s.isPaused ? "Reprendre" : "Démarrer"
    }

    private func primarySymbol(_ s: TimerSnapshot, finished: Bool) -> String {
        if finished { return "arrow.right" }
        if s.mode == .routine, endsStep(s) || store.primaryEndsPhase { return "checkmark" }
        if store.primaryEndsPhase { return "cup.and.saucer.fill" }
        return s.isRunning ? "pause.fill" : "play.fill"
    }
}

// MARK: - À suivre

/// Colonne de droite en écran partagé : intention, prochaines étapes ou prochaines phases.
struct LandscapeUpNext: View {
    var store: TimerStore
    var now: Date

    var body: some View {
        let s = store.snapshot
        VStack(alignment: .leading, spacing: 14) {
            if !s.config.intention.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Intention")
                        .font(.system(.caption, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .textCase(.uppercase)
                    Text(s.config.intention)
                        .font(.system(.title3, design: .rounded).weight(.medium))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(2)
                }
            }
            Text("À suivre")
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .textCase(.uppercase)
            let entries = UpNext.entries(for: s, strategy: store.strategy, now: now)
            if entries.isEmpty {
                Text("C'est la dernière ligne droite.")
                    .font(.system(.body, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(entries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.symbol)
                            .font(.body)
                            .foregroundStyle(Theme.accent(for: entry.phase))
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title)
                                .font(.system(.body, design: .rounded).weight(.medium))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            if let detail = entry.detail {
                                Text(detail)
                                    .font(.system(.caption, design: .rounded))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                        Spacer(minLength: 0)
                        if let start = entry.startsAt {
                            Text(start, format: .dateTime.hour().minute())
                                .font(.system(.subheadline, design: .rounded).monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
            if let end = s.estimatedEnd(at: now) {
                Text("Fin prévue à \(end.formatted(.dateTime.hour().minute()))")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 44)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
#endif
