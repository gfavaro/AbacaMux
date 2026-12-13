import AppKit
import MASShortcut
import SwiftUI

/// The mode browser: every non-main mode's bindings (chords, taps, and
/// read-only sequences), editable in place. Mode options (timeout,
/// indicator) stay TOML-only and are summarized, not edited, here.
struct ModesBindingsSection: View {
    var model: ShortcutSettingsModel
    var query: String

    var body: some View {
        ForEach(model.modeInfos()) { info in
            ModeBindingsSectionView(model: model, info: info, query: query)
        }
        if model.modeInfos().isEmpty {
            Section("Modes") {
                SettingsDescription("No extra modes defined. Add one in TOML under [mode.<name>] (see Config & Reference › Keyboard) — e.g. a leader mode entered with a chord like alt-cmd-space.")
            }
        }
    }
}

private struct ModeBindingsSectionView: View {
    var model: ShortcutSettingsModel
    let info: ShortcutSettingsModel.ModeInfo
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

    private var summaryLine: String {
        var parts: [String] = []
        parts.append(info.timeoutMs > 0 ? "timeout \(info.timeoutMs) ms" : "no timeout")
        if info.showIndicator {
            parts.append("indicator on" + (info.indicatorColor.map { " \($0)" } ?? ""))
        }
        if info.exitOnUnboundKey { parts.append("exits on unbound key") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        let chords = filtered(info.chords)
        let taps = filtered(info.taps)
        let sequences = filtered(info.sequences)
        let searching = !query.isEmpty
        if !searching || !chords.isEmpty || !taps.isEmpty || !sequences.isEmpty {
            Section {
                SettingsDescription(summaryLine)
                ForEach(chords) { row in
                    BindingChordRow(model: model, modeName: info.name, summary: row)
                }
                ForEach(taps) { row in
                    BindingTapRow(model: model, modeName: info.name, summary: row)
                }
                ForEach(sequences) { row in
                    HStack(spacing: SpacingToken.s) {
                        Text(row.notation)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(row.command)
                            .font(.system(.body, design: .monospaced))
                            .lineLimit(1)
                        Spacer()
                        Text("sequence").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Sequence \(row.notation) runs \(row.command) (read-only)")
                }
                if !searching {
                    HStack(spacing: SpacingToken.s) {
                        ShortcutRecorderView(
                            title: "New shortcut in mode \(info.name)",
                            shortcut: $newChordShortcut,
                            onChange: { _ in }
                        )
                        .frame(width: 160, height: 28)
                        TextField("Command", text: $newChordCommand)
                            .font(.system(.body, design: .monospaced))
                            .onSubmit(addChord)
                        Button("Add") { addChord() }
                            .disabled(newChordShortcut == nil || newChordCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    HStack(spacing: SpacingToken.s) {
                        TextField("right-cmd", text: $newTapNotation)
                            .font(.system(.body, design: .monospaced))
                            .frame(width: 110)
                            .accessibilityLabel("Modifier tap key in mode \(info.name)")
                        TextField("Command for the tap", text: $newTapCommand)
                            .font(.system(.body, design: .monospaced))
                            .onSubmit(addTap)
                        Button("Add") { addTap() }
                            .disabled(newTapCommand.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            } header: {
                Text("Mode \(info.name)")
            } footer: {
                Text("Sequences are read-only here; mode options (timeout, indicator) are edited in TOML.")
            }
        }
    }

    // The add fields clear only when the queued save actually lands; a
    // validation error or a failed write keeps what the user typed. Fields
    // edited again while the save was in flight are left alone.
    private func addChord() {
        guard let shortcut = newChordShortcut, let submittedNotation = notation(from: shortcut) else { return }
        let submittedCommand = newChordCommand
        model.addModeBinding(modeName: info.name, notation: submittedNotation, command: submittedCommand, kind: .chord) {
            if newChordCommand == submittedCommand { newChordCommand = "" }
            if let current = newChordShortcut, notation(from: current) == submittedNotation { newChordShortcut = nil }
        }
    }

    private func addTap() {
        let submittedCommand = newTapCommand
        model.addModeBinding(modeName: info.name,
                             notation: newTapNotation.trimmingCharacters(in: .whitespaces),
                             command: submittedCommand, kind: .tap) {
            if newTapCommand == submittedCommand { newTapCommand = "" }
        }
    }
}

