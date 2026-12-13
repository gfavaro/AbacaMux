import MASShortcut
import SwiftUI

/// Shared chord/tap row editors for custom (main mode) and mode bindings.
/// `modeName == nil` is the custom/main table; presentation differences
/// (mode-qualified accessibility labels and delete-dialog text) are derived
/// from it, logic dispatches to the already-unified model methods. Row
/// identity stays `Summary.id` at the call sites, so in-progress edits and
/// delete confirmations survive reloads exactly as before the extraction.
struct BindingChordRow: View {
    var model: ShortcutSettingsModel
    var modeName: String? = nil
    let summary: ShortcutSettingsModel.Summary
    @State private var commandText: String
    @State private var lastCommittedCommand: String
    @State private var confirmsDelete = false

    init(model: ShortcutSettingsModel, modeName: String? = nil, summary: ShortcutSettingsModel.Summary) {
        self.model = model
        self.modeName = modeName
        self.summary = summary
        _commandText = State(initialValue: summary.command)
        _lastCommittedCommand = State(initialValue: summary.command)
    }

    private var suffix: String { modeName.map { " in mode \($0)" } ?? "" }

    private func commitCommand() {
        guard commandText != lastCommittedCommand else { return }
        lastCommittedCommand = commandText
        if let modeName {
            model.setModeBindingCommand(modeName: modeName, summary: summary, command: commandText, kind: .chord)
        } else {
            model.setCustomBindingCommand(commandText, for: summary, kind: .chord)
        }
    }

    var body: some View {
        HStack(spacing: SpacingToken.s) {
            ShortcutRecorderView(
                title: modeName == nil ? "Custom shortcut \(summary.notation)" : "Shortcut \(summary.notation)\(suffix)",
                shortcut: Binding(
                    get: { masShortcut(from: summary.notation) },
                    set: { shortcut in
                        if let shortcut, let submittedNotation = notation(from: shortcut) {
                            if let modeName {
                                model.setModeBindingNotation(modeName: modeName, summary: summary, newNotation: submittedNotation, kind: .chord)
                            } else {
                                model.setCustomBindingNotation(submittedNotation, for: summary, kind: .chord)
                            }
                        }
                    }
                ),
                onChange: { _ in }
            )
            .frame(width: 160, height: 28)
            TextField("Command", text: $commandText)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Command for \(summary.notation)\(suffix)")
                .onSubmit(commitCommand)
                .settingsCommitOnBlur(commitCommand)
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .labelStyle(.iconOnly)
            .help("Delete this shortcut")
            .accessibilityLabel("Delete shortcut \(summary.notation)\(suffix)")
        }
        .onChange(of: summary.command) { _, newValue in
            commandText = newValue
            lastCommittedCommand = newValue
        }
        .confirmationDialog("Delete this shortcut?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let modeName {
                    model.deleteModeBinding(modeName: modeName, summary: summary, kind: .chord)
                } else {
                    model.deleteCustomBinding(summary, kind: .chord)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(modeName.map { "Mode \($0): \(summary.notation) — \(summary.command)" }
                ?? "\(summary.notation) — \(summary.command)")
        }
    }
}

struct BindingTapRow: View {
    var model: ShortcutSettingsModel
    var modeName: String? = nil
    let summary: ShortcutSettingsModel.Summary
    @State private var notationText: String
    @State private var commandText: String
    @State private var lastCommittedNotation: String
    @State private var lastCommittedCommand: String
    @State private var confirmsDelete = false

    init(model: ShortcutSettingsModel, modeName: String? = nil, summary: ShortcutSettingsModel.Summary) {
        self.model = model
        self.modeName = modeName
        self.summary = summary
        _notationText = State(initialValue: summary.notation)
        _commandText = State(initialValue: summary.command)
        _lastCommittedNotation = State(initialValue: summary.notation)
        _lastCommittedCommand = State(initialValue: summary.command)
    }

    private var suffix: String { modeName.map { " in mode \($0)" } ?? "" }

    private func commitNotation() {
        let notation = notationText.trimmingCharacters(in: .whitespaces)
        guard notation != lastCommittedNotation else { return }
        lastCommittedNotation = notation
        if let modeName {
            model.setModeBindingNotation(modeName: modeName, summary: summary, newNotation: notation, kind: .tap)
        } else {
            model.setTapBindingNotation(notation, for: summary)
        }
    }

    private func commitCommand() {
        guard commandText != lastCommittedCommand else { return }
        lastCommittedCommand = commandText
        if let modeName {
            model.setModeBindingCommand(modeName: modeName, summary: summary, command: commandText, kind: .tap)
        } else {
            model.setCustomBindingCommand(commandText, for: summary, kind: .tap)
        }
    }

    var body: some View {
        HStack(spacing: SpacingToken.s) {
            Text(displayBindingNotation(summary.notation))
                .font(.system(.body, design: .monospaced))
                .frame(width: 90, alignment: .leading)
                .accessibilityLabel("Modifier tap \(summary.notation)\(suffix)")
            TextField("right-cmd", text: $notationText)
                .font(.system(.body, design: .monospaced))
                .frame(width: 110)
                .accessibilityLabel("Modifier side for tap \(summary.notation)\(suffix)")
                .onSubmit(commitNotation)
                .settingsCommitOnBlur(commitNotation)
            TextField("Command", text: $commandText)
                .font(.system(.body, design: .monospaced))
                .accessibilityLabel("Command for tap \(summary.notation)\(suffix)")
                .onSubmit(commitCommand)
                .settingsCommitOnBlur(commitCommand)
            Button(role: .destructive) {
                confirmsDelete = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .labelStyle(.iconOnly)
            .help("Delete this tap shortcut")
            .accessibilityLabel("Delete tap shortcut \(summary.notation)\(suffix)")
        }
        .onChange(of: summary.command) { _, newValue in
            commandText = newValue
            lastCommittedCommand = newValue
        }
        .onChange(of: summary.notation) { _, newValue in
            notationText = newValue
            lastCommittedNotation = newValue
        }
        .confirmationDialog("Delete this tap shortcut?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let modeName {
                    model.deleteModeBinding(modeName: modeName, summary: summary, kind: .tap)
                } else {
                    model.deleteCustomBinding(summary, kind: .tap)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(modeName.map { "Mode \($0): \(summary.notation) — \(summary.command)" }
                ?? "\(summary.notation) — \(summary.command)")
        }
    }
}
