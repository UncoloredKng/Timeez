import SwiftUI

/// Pastille d'étiquette.
struct TagChip: View {
    var tag: SessionTag

    var body: some View {
        Label(tag.title, systemImage: tag.symbol)
            .font(.system(.caption, design: .rounded).weight(.medium))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.surface, in: Capsule())
    }
}

/// Modification de l'intention et de l'étiquette (pendant ou après la session).
struct SessionDetailsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var intention: String
    @State var tag: SessionTag?
    var onSave: (String, SessionTag?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Intention", text: $intention, prompt: Text("Ex. Rédiger le chapitre 2"))
                    TagPicker(tag: $tag)
                }
            }
            .navigationTitle("Intention")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") {
                        onSave(intention.trimmingCharacters(in: .whitespacesAndNewlines), tag)
                        dismiss()
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 360, minHeight: 220)
            #endif
        }
        #if os(iOS)
        .presentationDetents([.medium])
        #endif
    }
}

#if !os(watchOS)
/// Prolonger (+1 / +5 / +10 min) et Arrêter la session.
struct SessionExtrasRow: View {
    var store: TimerStore

    var body: some View {
        let s = store.snapshot
        HStack(spacing: 12) {
            if s.plannedDuration != nil {
                Menu {
                    Button("+1 min") { store.send(.extend(60)) }
                    Button("+5 min") { store.send(.extend(5 * 60)) }
                    Button("+10 min") { store.send(.extend(10 * 60)) }
                } label: {
                    Label("Prolonger", systemImage: "plus.circle")
                        .modifier(ExtraButtonStyle())
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
            }
            if s.sessionStartedAt != nil {
                Button {
                    store.send(.stop)
                } label: {
                    Label("Arrêter", systemImage: "stop.fill")
                        .modifier(ExtraButtonStyle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(minHeight: 34)
    }
}

struct ExtraButtonStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(.subheadline, design: .rounded).weight(.medium))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Theme.surface, in: Capsule())
    }
}
#endif

/// Fin de session : récapitulatif, recommencer, enregistrer comme template.
struct SessionEndView: View {
    var store: TimerStore
    var onSaveTemplate: () -> Void

    var body: some View {
        let s = store.snapshot
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(Theme.success)
                    .padding(.top, 32)
                Text("Session terminée")
                    .font(.system(.title2, design: .rounded).weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                if !s.config.title.isEmpty {
                    Text(s.config.title).foregroundStyle(Theme.textSecondary)
                }
                if !s.config.intention.isEmpty {
                    Text("« \(s.config.intention) »")
                        .font(.system(.body, design: .serif).italic())
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                }
                if s.mode == .routine {
                    RoutineSummaryView(snapshot: s)
                } else {
                    HStack(spacing: 12) {
                        StatTile(value: "\(s.completedFocusCount)", label: s.completedFocusCount > 1 ? "focus terminés" : "focus terminé")
                        if let start = s.sessionStartedAt {
                            StatTile(value: formatMinutes(s.updatedAt.timeIntervalSince(start)), label: "au total")
                        }
                    }
                }
                Text(encouragement(s))
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button {
                        store.primaryAction()
                    } label: {
                        Label("Recommencer", systemImage: "arrow.counterclockwise")
                            .font(.system(.headline, design: .rounded))
                            .frame(maxWidth: 280)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.focus)
                    if s.config.isQuickLaunch {
                        Button(action: onSaveTemplate) {
                            Label("Enregistrer comme template", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: 280)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.bordered)
                        .tint(Theme.textSecondary)
                    }
                }
                .padding(.top, 8)
            }
            .padding()
            .frame(maxWidth: .infinity)
        }
    }

    private func encouragement(_ s: TimerSnapshot) -> String {
        if s.completedFocusCount == 0 && s.mode != .routine {
            return String(localized: "Chaque début compte. À la prochaine !")
        }
        return String(localized: "Bien joué. Prends le temps de souffler avant la suite.")
    }
}

/// Petite tuile de chiffre clé.
struct StatTile: View {
    var value: String
    var label: LocalizedStringKey
    var color: Color = Theme.textPrimary

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.semibold).monospacedDigit())
                .foregroundStyle(color)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label)
                .font(.system(.caption, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 6)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// « 1 h 25 », « 42 min », « 30 s ».
public func formatMinutes(_ interval: TimeInterval) -> String {
    let total = Int(max(0, interval))
    if total < 60 { return String(localized: "\(total) s") }
    let minutes = Int((Double(total) / 60).rounded())
    if minutes < 60 { return String(localized: "\(minutes) min") }
    let h = minutes / 60, m = minutes % 60
    return m == 0 ? String(localized: "\(h) h") : String(localized: "\(h) h \(String(format: "%02d", m))")
}
