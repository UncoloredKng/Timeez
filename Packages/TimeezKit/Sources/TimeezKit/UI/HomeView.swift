import SwiftUI
import SwiftData

#if !os(watchOS)

/// Ce que l'utilisateur s'apprête à lancer (feuille « Démarrer »).
struct LaunchRequest: Identifiable {
    let id = UUID()
    var title: String
    var symbol: String
    var colorHex: Int
    var config: SessionConfig
}

/// Accueil : session en cours, lancement rapide, templates et routines.
public struct HomeView: View {
    @Bindable var store: TimerStore
    var onLaunch: () -> Void

    @Environment(\.modelContext) private var context
    @Query(sort: \TemplateRecord.sortIndex) private var templates: [TemplateRecord]
    @Query(sort: \RoutineRecord.sortIndex) private var routines: [RoutineRecord]

    @State private var launch: LaunchRequest?
    @State private var editingTemplate: TemplateRecord?
    @State private var creatingTemplate = false
    @State private var editingRoutine: RoutineRecord?
    @State private var creatingRoutine = false

    public init(store: TimerStore, onLaunch: @escaping () -> Void) {
        self.store = store
        self.onLaunch = onLaunch
    }

    public var body: some View {
        NavigationStack {
            List {
                if !store.snapshot.isOver, store.snapshot.sessionStartedAt != nil {
                    Section {
                        Button(action: onLaunch) { CurrentSessionRow(store: store) }
                            .buttonStyle(.plain)
                    }
                }

                Section("Lancement rapide") {
                    HStack(spacing: 12) {
                        QuickLaunchButton(title: "Pomodoro", symbol: "timer", color: Theme.focus) {
                            var config = store.preferences.quickConfig
                            config.mode = .pomodoro
                            launch = LaunchRequest(title: String(localized: "Pomodoro"), symbol: "timer", colorHex: Theme.palette[0], config: config)
                        }
                        QuickLaunchButton(title: "Flowmodoro", symbol: "water.waves", color: Theme.longBreak) {
                            var config = store.preferences.quickConfig
                            config.mode = .flowmodoro
                            launch = LaunchRequest(title: String(localized: "Flowmodoro"), symbol: "water.waves", colorHex: Theme.palette[2], config: config)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                }

                Section {
                    ForEach(templates) { template in
                        Button {
                            launch = LaunchRequest(title: template.name, symbol: template.symbol, colorHex: template.colorHex, config: template.config())
                        } label: {
                            LibraryRow(symbol: template.symbol, colorHex: template.colorHex, title: template.name, subtitle: template.summary, tag: template.tag, isFavorite: template.isFavorite)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { delete(template) } label: { Label("Supprimer", systemImage: "trash") }
                            Button { duplicate(template) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }.tint(Theme.longBreak)
                        }
                        .swipeActions(edge: .leading) {
                            Button { template.isFavorite.toggle(); context.saveLibrary() } label: {
                                Label(template.isFavorite ? "Retirer des favoris" : "Favori", systemImage: template.isFavorite ? "star.slash" : "star")
                            }
                            .tint(Theme.step)
                        }
                        .contextMenu {
                            Button { editingTemplate = template } label: { Label("Modifier", systemImage: "pencil") }
                            Button { duplicate(template) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                            Button { template.isFavorite.toggle(); context.saveLibrary() } label: {
                                Label(template.isFavorite ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: "star")
                            }
                            Button(role: .destructive) { delete(template) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                    }
                    .onMove(perform: moveTemplates)
                } header: {
                    Text("Templates")
                } footer: {
                    Text("Touche pour démarrer. Maintiens appuyé pour modifier, dupliquer ou supprimer.")
                }

                Section("Routines") {
                    ForEach(routines) { routine in
                        Button {
                            launch = LaunchRequest(title: routine.name, symbol: routine.symbol, colorHex: routine.colorHex, config: routine.config())
                        } label: {
                            LibraryRow(symbol: routine.symbol, colorHex: routine.colorHex, title: routine.name, subtitle: RoutineFormat.summary(routine), tag: routine.tag, isFavorite: routine.isFavorite)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { context.delete(routine); context.saveLibrary(); RoutineReminders.reschedule(context) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                        .contextMenu {
                            Button { editingRoutine = routine } label: { Label("Modifier", systemImage: "pencil") }
                            Button { duplicate(routine) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { context.delete(routine); context.saveLibrary(); RoutineReminders.reschedule(context) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                    }
                    .onMove(perform: moveRoutines)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Timeez")
            .toolbar {
                #if os(iOS)
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                #endif
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { creatingTemplate = true } label: { Label("Nouveau template", systemImage: "flame") }
                        Button { creatingRoutine = true } label: { Label("Nouvelle routine", systemImage: "list.bullet") }
                    } label: {
                        Label("Ajouter", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $launch) { request in
                StartSessionSheet(request: request) { config in
                    store.begin(config)
                    launch = nil
                    onLaunch()
                }
            }
            .sheet(item: $editingTemplate) { TemplateEditorView(record: $0) }
            .sheet(isPresented: $creatingTemplate) { TemplateEditorView(record: nil) }
            .sheet(item: $editingRoutine) { RoutineEditorView(record: $0) }
            .sheet(isPresented: $creatingRoutine) { RoutineEditorView(record: nil) }
        }
        .tint(Theme.focus)
    }

    private func delete(_ template: TemplateRecord) {
        context.delete(template)
        context.saveLibrary()
    }

    private func duplicate(_ template: TemplateRecord) {
        var draft = TemplateDraft(template)
        draft.name = String(localized: "\(template.name) (copie)")
        draft.isFavorite = false
        let copy = TemplateRecord(name: "", sortIndex: template.sortIndex)
        draft.apply(to: copy)
        for other in templates where other.sortIndex > template.sortIndex { other.sortIndex += 1 }
        copy.sortIndex = template.sortIndex + 1
        context.insert(copy)
        context.saveLibrary()
    }

    private func duplicate(_ routine: RoutineRecord) {
        let copy = RoutineRecord(name: String(localized: "\(routine.name) (copie)"), symbol: routine.symbol, colorHex: routine.colorHex, tag: routine.tag, steps: routine.steps.map { var s = $0; s.id = UUID(); return s }, schedule: nil, sortIndex: routine.sortIndex + 1)
        for other in routines where other.sortIndex > routine.sortIndex { other.sortIndex += 1 }
        context.insert(copy)
        context.saveLibrary()
    }

    private func moveTemplates(from source: IndexSet, to destination: Int) {
        var ordered = templates
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, template) in ordered.enumerated() { template.sortIndex = index }
        context.saveLibrary()
    }

    private func moveRoutines(from source: IndexSet, to destination: Int) {
        var ordered = routines
        ordered.move(fromOffsets: source, toOffset: destination)
        for (index, routine) in ordered.enumerated() { routine.sortIndex = index }
        context.saveLibrary()
    }
}

// MARK: - Composants de l'accueil

struct LibraryRow: View {
    var symbol: String
    var colorHex: Int
    var title: String
    var subtitle: String
    var tag: SessionTag?
    var isFavorite: Bool

    var body: some View {
        HStack(spacing: 12) {
            IconBadge(symbol: symbol, colorHex: colorHex)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    if isFavorite {
                        Image(systemName: "star.fill").font(.caption2).foregroundStyle(Theme.step)
                    }
                }
                HStack(spacing: 6) {
                    Text(subtitle)
                    if let tag {
                        Text("·")
                        Text(tag.title)
                    }
                }
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "play.fill")
                .font(.caption)
                .foregroundStyle(Theme.color(hex: colorHex))
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct QuickLaunchButton: View {
    var title: LocalizedStringKey
    var symbol: String
    var color: Color
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3)
                Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(color)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct CurrentSessionRow: View {
    var store: TimerStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let s = store.snapshot
            HStack(spacing: 12) {
                Image(systemName: s.isRunning ? "waveform" : "pause.fill")
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent(for: s.phase), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.config.title.isEmpty ? String(localized: "Session en cours") : s.config.title)
                        .font(.system(.body, design: .rounded).weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(phaseLabel(s))
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Text(timeText(s, now: context.date))
                    .font(.system(.title3, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.vertical, 4)
        }
    }

    private func phaseLabel(_ s: TimerSnapshot) -> String {
        if let item = s.currentItem { return item.title }
        return s.phase.isBreak ? String(localized: "Pause") : String(localized: "Focus")
    }

    private func timeText(_ s: TimerSnapshot, now: Date) -> String {
        if let remaining = s.remaining(at: now) { return formatDuration(remaining) }
        return formatDuration(s.elapsed(at: now), countingUp: true)
    }
}

/// Feuille « Démarrer » : intention facultative et étiquette.
struct StartSessionSheet: View {
    let request: LaunchRequest
    var onStart: (SessionConfig) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var intention = ""
    @State private var tag: SessionTag?

    init(request: LaunchRequest, onStart: @escaping (SessionConfig) -> Void) {
        self.request = request
        self.onStart = onStart
        _tag = State(initialValue: request.config.tag)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        IconBadge(symbol: request.symbol, colorHex: request.colorHex, size: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(request.title).font(.system(.title3, design: .rounded).weight(.semibold))
                            Text(summary).font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                Section {
                    TextField("Intention (facultatif)", text: $intention, prompt: Text("Ex. Rédiger le chapitre 2"))
                    TagPicker(tag: $tag)
                } footer: {
                    Text("Tu pourras les modifier pendant ou après la session.")
                }
                Section {
                    Button {
                        var config = request.config
                        config.intention = intention.trimmingCharacters(in: .whitespacesAndNewlines)
                        config.tag = tag
                        onStart(config)
                    } label: {
                        Label("Démarrer", systemImage: "play.fill")
                            .font(.system(.headline, design: .rounded))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.color(hex: request.colorHex))
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Démarrer")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 380, minHeight: 360)
            #endif
        }
        #if os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }

    private var summary: String {
        let c = request.config
        if c.mode == .routine, let plan = c.routine {
            return RoutineFormat.summary(steps: plan.steps)
        }
        return TemplateRecord.summary(mode: c.mode, pomodoro: c.pomodoro, flowmodoro: c.flowmodoro)
    }
}
#endif
