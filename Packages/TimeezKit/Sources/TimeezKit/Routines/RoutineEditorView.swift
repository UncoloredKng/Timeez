import SwiftUI
import SwiftData

/// Éditeur de routine (étape B).
struct RoutineEditorView: View {
    let record: RoutineRecord?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Text("L'éditeur de routines arrive à l'étape suivante.")
                .foregroundStyle(Theme.textSecondary)
                .padding()
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
    }
}

/// Rappels des routines planifiées (étape B).
@MainActor
enum RoutineReminders {
    static func reschedule(_ context: ModelContext) {}
}
