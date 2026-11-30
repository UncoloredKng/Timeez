import SwiftUI
import SwiftData

/// Brouillon de template, édité avant d'être enregistré.
struct TemplateDraft: Equatable {
    var name = ""
    var symbol = "flame.fill"
    var colorHex = Theme.palette[0]
    var tag: SessionTag?
    var mode: TimerMode = .pomodoro
    var pomodoro = PomodoroSettings.standard
    var flowmodoro = FlowmodoroSettings.standard
    var isFavorite = false

    init() {}

    init(_ record: TemplateRecord) {
        name = record.name
        symbol = record.symbol
        colorHex = record.colorHex
        tag = record.tag
        mode = record.mode
        pomodoro = record.pomodoro
        flowmodoro = record.flowmodoro
        isFavorite = record.isFavorite
    }

    /// Depuis une session (« Enregistrer comme template »).
    init(config: SessionConfig) {
        name = config.intention.isEmpty ? "" : config.intention
        tag = config.tag
        mode = config.mode == .routine ? .pomodoro : config.mode
        pomodoro = config.pomodoro
        flowmodoro = config.flowmodoro
    }

    func apply(to record: TemplateRecord) {
        record.name = name.trimmingCharacters(in: .whitespaces).isEmpty ? String(localized: "Sans titre") : name
        record.symbol = symbol
        record.colorHex = colorHex
        record.tag = tag
        record.mode = mode
        record.pomodoro = pomodoro
        record.flowmodoro = flowmodoro
        record.isFavorite = isFavorite
    }
}

/// Création / modification d'un template.
struct TemplateEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \TemplateRecord.sortIndex) private var templates: [TemplateRecord]

    let record: TemplateRecord?
    @State private var draft: TemplateDraft

    init(record: TemplateRecord?, draft: TemplateDraft? = nil) {
        self.record = record
        _draft = State(initialValue: draft ?? record.map(TemplateDraft.init) ?? TemplateDraft())
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom", text: $draft.name)
                    TagPicker(tag: $draft.tag)
                    Toggle("Favori", isOn: $draft.isFavorite)
                }
                Section("Apparence") {
                    SymbolGrid(symbol: $draft.symbol, color: Theme.color(hex: draft.colorHex))
                    ColorRow(colorHex: $draft.colorHex)
                }
                Section {
                    Picker("Méthode", selection: $draft.mode) {
                        ForEach(TimerMode.focusModes, id: \.self) { Text($0.title).tag($0) }
                    }
                    #if !os(watchOS)
                    .pickerStyle(.segmented)
                    #endif
                }
                switch draft.mode {
                case .flowmodoro: FlowmodoroSettingsSections(settings: $draft.flowmodoro)
                default: PomodoroSettingsSections(settings: $draft.pomodoro)
                }
            }
            .navigationTitle(record == nil ? "Nouveau template" : "Modifier")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 420, minHeight: 520)
            #endif
        }
        .tint(Theme.focus)
    }

    private func save() {
        let target = record ?? {
            let new = TemplateRecord(name: "", sortIndex: (templates.map(\.sortIndex).max() ?? -1) + 1)
            context.insert(new)
            return new
        }()
        draft.apply(to: target)
        context.saveLibrary()
        dismiss()
    }
}

/// Grille d'icônes SF Symbols.
struct SymbolGrid: View {
    @Binding var symbol: String
    var color: Color

    private let columns = [GridItem(.adaptive(minimum: 40), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Theme.symbols, id: \.self) { name in
                Button {
                    symbol = name
                } label: {
                    Image(systemName: name)
                        .font(.body)
                        .frame(width: 38, height: 38)
                        .foregroundStyle(symbol == name ? .white : Theme.textSecondary)
                        .background(symbol == name ? color : Theme.track.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Choix de couleur dans la palette.
struct ColorRow: View {
    @Binding var colorHex: Int

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Theme.palette, id: \.self) { hex in
                Button {
                    colorHex = hex
                } label: {
                    Circle()
                        .fill(Theme.color(hex: hex))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(.white, lineWidth: colorHex == hex ? 3 : 0))
                        .overlay(Circle().strokeBorder(Theme.textSecondary.opacity(colorHex == hex ? 0.6 : 0), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Pastille d'icône colorée (templates, routines).
struct IconBadge: View {
    var symbol: String
    var colorHex: Int
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Theme.color(hex: colorHex), in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}
