import AppKit
import MASShortcut
import SwiftUI

/// The nerds' own bindings: entries in [mode.main.binding] and
/// [mode.main.binding-tap] that are not one of the curated actions above.
/// Chord rows rebind with a recorder; tap rows edit their modifier side as
/// notation. Commands are text so any script the TOML accepts works here.
struct CustomBindingsSection: View {
    var model: ShortcutSettingsModel
    var query: String

    @State private var newChordShortcut: MASShortcut?
    @State private var newChordCommand = ""
    @State private var newTapNotation = "right-cmd"
    @State private var newTapCommand = ""

    private func filtered(_ rows: [ShortcutSettingsModel.Summary]) -> [ShortcutSettingsModel.Summary] {
        guard !query.isEmpty else { return rows }
        return rows.filter {
            $0.notation.localizedCaseInsensitiveContains(query) || $0.command.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        let chords = filtered(model.customBindings(kind: .chord))
        let taps = filtered(model.customBindings(kind: .tap))
        Section {
            if chords.isEmpty && taps.isEmpty {
                SettingsDescription("None yet. Bindings you add in TOML — app launchers, scripts, anything the curated list does not cover — appear here for rebinding and editing.")
            }
            ForEach(chords) { row in
                BindingChordRow(model: model, summary: row)
            }
            ForEach(taps) { row in
                BindingTapRow(model: model, summary: row)
            }
        } header: {
            Text("Your shortcuts")
        } footer: {
            Text("Multi-step sequences (a leader key followed by another key) stay in TOML for now; everything else here edits the same [mode.main.binding] and [mode.main.binding-tap] tables.")
        }

        Section("Add your own") {
            HStack(spacing: SpacingToken.s) {
                ShortcutRecorderView(
                    title: "New custom shortcut",
                    shortcut: $newChordShortcut,
                    onChange: { _ in }
                )
                .frame(width: 160, height: 28)
                TextField("Command, e.g. exec-and-forget open -a Safari", text: $newChordCommand)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit(addChord)
                Button("Add") { addChord() }
                    .disabled(newChordShortcut == nil || newChordCommand.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            HStack(spacing: SpacingToken.s) {
                TextField("right-cmd", text: $newTapNotation)
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 110)
                    .accessibilityLabel("Modifier tap key")
                TextField("Command for the tap", text: $newTapCommand)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit(addTap)
                Button("Add") { addTap() }
                    .disabled(newTapCommand.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            SettingsDescription("Chain commands with `; ` to run several in sequence, for example `palette --group-by-workspace; mode main`. Command fields save on Return or when you leave the field.")
        }
    }

    // The add fields clear only when the queued save actually lands; a
    // validation error or a failed write keeps what the user typed. Fields
    // edited again while the save was in flight are left alone.
    private func addChord() {
        guard let shortcut = newChordShortcut, let submittedNotation = notation(from: shortcut) else { return }
        let submittedCommand = newChordCommand
        model.addCustomBinding(notation: submittedNotation, command: submittedCommand, kind: .chord) {
            if newChordCommand == submittedCommand { newChordCommand = "" }
            if let current = newChordShortcut, notation(from: current) == submittedNotation { newChordShortcut = nil }
        }
    }

    private func addTap() {
        let submittedCommand = newTapCommand
        model.addCustomBinding(notation: newTapNotation.trimmingCharacters(in: .whitespaces),
                               command: submittedCommand, kind: .tap) {
            if newTapCommand == submittedCommand { newTapCommand = "" }
        }
    }
}

