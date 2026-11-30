import SwiftUI
import SwiftData

#if !os(watchOS)

/// Brouillon de routine.
struct RoutineDraft: Equatable {
    var name = ""
    var symbol = "sun.max.fill"
    var colorHex = Theme.palette[3]
    var tag: SessionTag?
    var steps: [RoutineStep] = []
    var schedule: RoutineSchedule?

    init() {}

    init(_ record: RoutineRecord) {
        name = record.name
        symbol = record.symbol
        colorHex = record.colorHex
        tag = record.tag
        steps = record.steps
        schedule = record.schedule
    }

    func apply(to record: RoutineRecord) {
        record.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Ma routine") : name
        record.symbol = symbol
        record.colorHex = colorHex
        record.tag = tag
        record.steps = steps
        record.schedule = schedule
    }
}

/// Éditeur de routine : étapes (ajouter, réordonner, dupliquer, supprimer) et planification.
struct RoutineEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \RoutineRecord.sortIndex) private var routines: [RoutineRecord]

    let record: RoutineRecord?
    @State private var draft: RoutineDraft
    @State private var editingStep: StepEditTarget?

    init(record: RoutineRecord?) {
        self.record = record
        _draft = State(initialValue: record.map(RoutineDraft.init) ?? RoutineDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom", text: $draft.name, prompt: Text("Ex. Routine du matin"))
                    TagPicker(tag: $draft.tag)
                }
                Section("Apparence") {
                    SymbolGrid(symbol: $draft.symbol, color: Theme.color(hex: draft.colorHex))
                    ColorRow(colorHex: $draft.colorHex)
                }
                Section {
                    ForEach(draft.steps) { step in
                        Button {
                            editingStep = StepEditTarget(step: step, isNew: false)
                        } label: {
                            StepRow(step: step)
                        }
                        .buttonStyle(.plain)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { draft.steps.removeAll { $0.id == step.id } } label: { Label("Supprimer", systemImage: "trash") }
                            Button { duplicate(step) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }.tint(Theme.longBreak)
                        }
                        .contextMenu {
                            Button { duplicate(step) } label: { Label("Dupliquer", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { draft.steps.removeAll { $0.id == step.id } } label: { Label("Supprimer", systemImage: "trash") }
                        }
                    }
                    .onMove { draft.steps.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { draft.steps.remove(atOffsets: $0) }
                    Menu {
                        ForEach(RoutineStepKind.allCases, id: \.self) { kind in
                            Button {
                                editingStep = StepEditTarget(step: RoutineStep(kind: kind, minutes: kind == .focus ? 25 : kind == .check ? 2 : 5), isNew: true)
                            } label: {
                                Label(kind.title, systemImage: kind.defaultSymbol)
                            }
                        }
                    } label: {
                        Label("Ajouter une étape", systemImage: "plus.circle.fill")
                    }
                } header: {
                    Text("Étapes")
                } footer: {
                    if !draft.steps.isEmpty {
                        Text("Durée prévue : \(formatMinutes(RoutinePlan(steps: draft.steps).plannedDuration)). Glisse pour réordonner (bouton Modifier).")
                    }
                }
                ScheduleSection(schedule: $draft.schedule, duration: RoutinePlan(steps: draft.steps).plannedDuration)
                if let record {
                    Section("Suivi") {
                        RoutineStatsSummary(routine: record)
                    }
                }
            }
            .navigationTitle(record == nil ? "Nouvelle routine" : "Modifier")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Enregistrer") { save() } }
                #if os(iOS)
                ToolbarItem(placement: .bottomBar) { EditButton() }
                #endif
            }
            .sheet(item: $editingStep) { target in
                StepEditorView(step: target.step, isNew: target.isNew) { updated in
                    if let index = draft.steps.firstIndex(where: { $0.id == updated.id }) {
                        draft.steps[index] = updated
                    } else {
                        draft.steps.append(updated)
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 440, minHeight: 560)
            #endif
        }
        .tint(Theme.focus)
    }

    private func duplicate(_ step: RoutineStep) {
        guard let index = draft.steps.firstIndex(where: { $0.id == step.id }) else { return }
        var copy = step
        copy.id = UUID()
        draft.steps.insert(copy, at: index + 1)
    }

    private func save() {
        let target = record ?? {
            let new = RoutineRecord(name: "", sortIndex: (routines.map(\.sortIndex).max() ?? -1) + 1)
            context.insert(new)
            return new
        }()
        draft.apply(to: target)
        context.saveLibrary()
        if draft.schedule?.reminderEnabled == true {
            PhaseNotifier().requestAuthorization()
        }
        RoutineReminders.reschedule(context)
        dismiss()
    }
}

struct StepEditTarget: Identifiable {
    var id: UUID { step.id }
    var step: RoutineStep
    var isNew: Bool
}

struct StepRow: View {
    var step: RoutineStep

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: step.symbol)
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.name.isEmpty ? step.kind.title : step.name)
                    .foregroundStyle(Theme.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Text(formatMinutes(step.plannedDuration))
                .font(.system(.subheadline, design: .rounded).monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
        }
        .contentShape(Rectangle())
    }

    private var color: Color {
        switch step.kind {
        case .timed, .check: Theme.step
        case .focus: Theme.focus
        case .breath: Theme.shortBreak
        }
    }

    private var detail: String {
        switch step.kind {
        case .timed: step.endsAutomatically ? String(localized: "Minutée · fin automatique") : String(localized: "Minutée · fin au tap")
        case .check: String(localized: "À cocher")
        case .breath: String(localized: "Pause / respiration")
        case .focus: String(localized: "Focus · ") + TemplateRecord.summary(mode: step.focusMode, pomodoro: step.focusPomodoro, flowmodoro: step.focusFlowmodoro)
        }
    }
}

/// Édition d'une étape.
struct StepEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \TemplateRecord.sortIndex) private var templates: [TemplateRecord]
    @State var step: RoutineStep
    var isNew: Bool
    var onSave: (RoutineStep) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $step.kind) {
                        ForEach(RoutineStepKind.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    TextField("Nom", text: $step.name, prompt: Text(step.kind.title))
                    switch step.kind {
                    case .timed:
                        MinutesStepper(title: "Durée", value: $step.minutes, range: 1...180, step: 1)
                        Toggle("Se termine automatiquement", isOn: $step.endsAutomatically)
                    case .check:
                        MinutesStepper(title: "Durée estimée", value: $step.minutes, range: 0...120, step: 1)
                    case .breath:
                        MinutesStepper(title: "Durée", value: $step.minutes, range: 1...60, step: 1)
                    case .focus:
                        EmptyView()
                    }
                    TextField("Note", text: $step.note, prompt: Text("Facultatif"), axis: .vertical)
                }
                if step.kind == .focus {
                    Section {
                        if !templates.isEmpty {
                            Menu {
                                ForEach(templates) { template in
                                    Button(template.name) { use(template) }
                                }
                            } label: {
                                Label("Reprendre les réglages d'un template", systemImage: "square.on.square")
                            }
                        }
                        Picker("Méthode", selection: $step.focusMode) {
                            ForEach(TimerMode.focusModes, id: \.self) { Text($0.title).tag($0) }
                        }
                        #if !os(watchOS)
                        .pickerStyle(.segmented)
                        #endif
                        if step.focusMode == .flowmodoro {
                            MinutesStepper(title: "Focus estimé", value: $step.minutes, range: 5...180, step: 5)
                        }
                    } header: {
                        Text("Bloc de focus")
                    } footer: {
                        Text(step.focusMode == .pomodoro ? "Un bloc Pomodoro enchaîne ses sessions et ses pauses (1 session si « illimité »)." : "Le focus compte vers le haut ; la pause qui suit est calculée.")
                    }
                    switch step.focusMode {
                    case .flowmodoro: FlowmodoroSettingsSections(settings: $step.focusFlowmodoro)
                    default: PomodoroSettingsSections(settings: $step.focusPomodoro)
                    }
                }
                Section("Icône") {
                    SymbolGrid(symbol: $step.symbol, color: Theme.step)
                }
            }
            .navigationTitle(isNew ? "Nouvelle étape" : "Étape")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Ajouter" : "OK") {
                        if step.kind == .focus, step.focusMode == .pomodoro {
                            step.minutes = step.focusPomodoro.focusMinutes
                        }
                        onSave(step)
                        dismiss()
                    }
                }
            }
            .onChange(of: step.kind) { old, new in
                if step.symbol == old.defaultSymbol { step.symbol = new.defaultSymbol }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 420, minHeight: 480)
            #endif
        }
    }

    private func use(_ template: TemplateRecord) {
        step.focusMode = template.mode
        step.focusPomodoro = template.pomodoro
        step.focusFlowmodoro = template.flowmodoro
        step.focusTemplateID = template.id
        if step.name.isEmpty { step.name = template.name }
        step.symbol = template.symbol
    }
}

/// Planification : jours, heure de début ou de fin visée, rappel.
struct ScheduleSection: View {
    @Binding var schedule: RoutineSchedule?
    var duration: TimeInterval

    var body: some View {
        Section {
            Toggle("Planifier", isOn: Binding(
                get: { schedule != nil },
                set: { schedule = $0 ? RoutineSchedule() : nil }
            ))
            if let current = schedule {
                WeekdayPicker(weekdays: Binding(get: { current.weekdays }, set: { schedule?.weekdays = $0 }))
                Picker("Heure de", selection: Binding(get: { current.anchor }, set: { schedule?.anchor = $0 })) {
                    Text("Début").tag(RoutineSchedule.Anchor.start)
                    Text("Fin visée").tag(RoutineSchedule.Anchor.end)
                }
                #if !os(watchOS)
                .pickerStyle(.segmented)
                #endif
                DatePicker(current.anchor == .start ? "Début" : "Finir à", selection: Binding(
                    get: { Calendar.current.date(from: DateComponents(hour: current.hour, minute: current.minute)) ?? .now },
                    set: { date in
                        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                        schedule?.hour = c.hour ?? 7
                        schedule?.minute = c.minute ?? 0
                    }
                ), displayedComponents: .hourAndMinute)
                Toggle("Rappel avec « Démarrer »", isOn: Binding(get: { current.reminderEnabled }, set: { schedule?.reminderEnabled = $0 }))
            }
        } header: {
            Text("Planification")
        } footer: {
            if let current = schedule, current.anchor == .end {
                let start = current.startTime(forDuration: duration)
                Text("Pour finir à \(String(format: "%02d:%02d", current.hour, current.minute)), commence à \(String(format: "%02d:%02d", start.hour, start.minute)).")
            }
        }
    }
}

struct WeekdayPicker: View {
    @Binding var weekdays: Set<Int>

    var body: some View {
        let symbols = Calendar.current.veryShortStandaloneWeekdaySymbols
        // Lundi en premier.
        let order = [2, 3, 4, 5, 6, 7, 1]
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let on = weekdays.contains(day)
                Button {
                    if on { weekdays.remove(day) } else { weekdays.insert(day) }
                } label: {
                    Text(symbols[day - 1].uppercased())
                        .font(.system(.footnote, design: .rounded).weight(.semibold))
                        .frame(width: 34, height: 34)
                        .foregroundStyle(on ? .white : Theme.textSecondary)
                        .background(on ? Theme.focus : Theme.track.opacity(0.6), in: Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }
}
#endif
