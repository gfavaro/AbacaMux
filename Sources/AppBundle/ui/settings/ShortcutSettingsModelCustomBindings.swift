import Common
import Foundation

extension ShortcutSettingsModel {
    enum CustomBindingKind: String, CaseIterable {
        case chord = "binding"
        case tap = "binding-tap"

        var title: String {
            switch self {
                case .chord: "Shortcut"
                case .tap: "Modifier tap"
            }
        }
    }

    func customBindings(kind: CustomBindingKind) -> [Summary] {
        switch kind {
            case .chord: customBindings
            case .tap: tapBindings
        }
    }

    /// Rebinds a nerd-authored chord by recording a new shortcut.
    func setCustomBindingNotation(_ notation: String, for summary: Summary, kind: CustomBindingKind) {
        guard kind == .chord else { return }
        submitBindingTableEdit(modeName: mainModeId, kind: kind) { rows, model in
            try model.renamingBinding(rows, from: summary, to: notation, modeName: mainModeId, kind: kind)
        }
    }

    /// Rebinds a modifier-tap entry; notation must name one modifier side.
    func setTapBindingNotation(_ notation: String, for summary: Summary) {
        guard TapModifierKey(rawValue: notation) != nil else {
            errorMessage = "A modifier tap names one side, such as right-cmd or left-alt."
            return
        }
        submitBindingTableEdit(modeName: mainModeId, kind: .tap) { rows, model in
            try model.renamingBinding(rows, from: summary, to: notation, modeName: mainModeId, kind: .tap)
        }
    }

    /// Changes the command an entry runs. A `; `-separated list chains commands.
    func setCustomBindingCommand(_ command: String, for summary: Summary, kind: CustomBindingKind) {
        guard let trimmed = validatedCommandScript(command, emptyMessage: "The command is empty.") else { return }
        submitBindingTableEdit(modeName: mainModeId, kind: kind) { rows, model in
            try model.replacingBindingCommand(rows, summary: summary, command: trimmed)
        }
    }

    func addCustomBinding(notation: String, command: String, kind: CustomBindingKind, onSaved: (() -> Void)? = nil) {
        guard !notation.isEmpty, let trimmed = validatedCommandScript(command) else {
            if notation.isEmpty { errorMessage = "Record a shortcut and enter a command first." }
            return
        }
        if kind == .tap, TapModifierKey(rawValue: notation) == nil {
            errorMessage = "A modifier tap names one side, such as right-cmd or left-alt."
            return
        }
        submitBindingTableEdit(modeName: mainModeId, kind: kind, onSaved: onSaved) { rows, model in
            try model.addingBinding(rows, notation: notation, command: trimmed, modeName: mainModeId, kind: kind)
        }
    }

    func deleteCustomBinding(_ summary: Summary, kind: CustomBindingKind) {
        submitBindingTableEdit(modeName: mainModeId, kind: kind) { rows, _ in
            rows.filter { $0.notation != summary.notation }
        }
    }
}

// MARK: - Mode browser (non-main modes)

extension ShortcutSettingsModel {
    struct ModeInfo: Identifiable {
        let name: String
        let timeoutMs: Int
        let showIndicator: Bool
        let indicatorColor: String?
        let exitOnUnboundKey: Bool
        let chords: [Summary]
        let taps: [Summary]
        let sequences: [Summary]

        var id: String { name }
    }

    /// Every defined mode except main, with its bindings as summaries.
    /// Unlike main, non-main modes have no managed actions: every binding
    /// in their tables is listed (and editable) here.
    func modeInfos() -> [ModeInfo] {
        config.modes.keys.sorted().filter { $0 != mainModeId }.map { name in
            guard let mode = config.modes[name] else { return ModeInfo(name: name, timeoutMs: 0, showIndicator: false, indicatorColor: nil, exitOnUnboundKey: false, chords: [], taps: [], sequences: []) }
            func summaries(_ bindings: [HotkeyBinding]) -> [Summary] {
                bindings.map { Summary(id: "binding:\($0.descriptionWithKeyNotation)", notation: $0.descriptionWithKeyNotation, command: $0.commands.prettyDescription) }
                    .sorted { $0.notation < $1.notation }
            }
            return ModeInfo(
                name: name,
                timeoutMs: mode.timeoutMs,
                showIndicator: mode.showIndicator,
                indicatorColor: mode.indicatorColor,
                exitOnUnboundKey: mode.exitOnUnboundKey,
                chords: summaries(Array(mode.bindings.values)),
                taps: mode.tapBindings.values.map { Summary(id: "tap:\($0.descriptionWithKeyNotation)", notation: $0.descriptionWithKeyNotation, command: $0.commands.prettyDescription) }
                    .sorted { $0.notation < $1.notation },
                sequences: mode.sequenceBindings.values.map { Summary(id: "sequence:\($0.descriptionWithKeyNotation)", notation: $0.descriptionWithKeyNotation, command: $0.commands.prettyDescription) }
                    .sorted { $0.notation < $1.notation },
            )
        }
    }

    private func modeSummaries(modeName: String, kind: CustomBindingKind) -> [Summary] {
        switch kind {
            case .chord:
                modeInfos().first { $0.name == modeName }?.chords ?? []
            case .tap:
                modeInfos().first { $0.name == modeName }?.taps ?? []
        }
    }

    func setModeBindingNotation(modeName: String, summary: Summary, newNotation: String, kind: CustomBindingKind) {
        if kind == .tap, TapModifierKey(rawValue: newNotation) == nil {
            errorMessage = "A modifier tap names one side, such as right-cmd or left-alt."
            return
        }
        submitBindingTableEdit(modeName: modeName, kind: kind) { rows, model in
            try model.renamingBinding(rows, from: summary, to: newNotation, modeName: modeName, kind: kind)
        }
    }

    func setModeBindingCommand(modeName: String, summary: Summary, command: String, kind: CustomBindingKind) {
        guard let trimmed = validatedCommandScript(command, emptyMessage: "The command is empty.") else { return }
        submitBindingTableEdit(modeName: modeName, kind: kind) { rows, model in
            try model.replacingBindingCommand(rows, summary: summary, command: trimmed)
        }
    }

    func deleteModeBinding(modeName: String, summary: Summary, kind: CustomBindingKind) {
        submitBindingTableEdit(modeName: modeName, kind: kind) { rows, _ in
            rows.filter { $0.notation != summary.notation }
        }
    }

    func addModeBinding(modeName: String, notation: String, command: String, kind: CustomBindingKind, onSaved: (() -> Void)? = nil) {
        guard !notation.isEmpty, let trimmed = validatedCommandScript(command) else {
            if notation.isEmpty { errorMessage = "Record a shortcut and enter a command first." }
            return
        }
        if kind == .tap, TapModifierKey(rawValue: notation) == nil {
            errorMessage = "A modifier tap names one side, such as right-cmd or left-alt."
            return
        }
        submitBindingTableEdit(modeName: modeName, kind: kind, onSaved: onSaved) { rows, model in
            try model.addingBinding(rows, notation: notation, command: trimmed, modeName: modeName, kind: kind)
        }
    }
}

// MARK: - Queued table edits
//
// Custom and mode bindings share one edit path. An edit is a transform of
// the table's rows, not a snapshot: it is validated once against the rows
// visible now (so the user hears about a conflict immediately) and then
// re-applied inside the save queue against the rows as they stand after
// every earlier save has reloaded. Two quick edits therefore compose
// instead of the second undoing the first, and a retry re-applies the
// transform to current state instead of writing a stale snapshot over
// whatever changed since. Transforms are idempotent — adding a binding
// that is already there with the same command, deleting an absent one,
// renaming to the current notation — so retrying after a save that reached
// disk but failed to reload is a no-op rather than a conflict.
//
// Only rows the transform actually changed are written; untouched rows
// keep their TOML lines verbatim (see updateCustomBindingConfig), so an
// edit never re-renders another binding through its display text.

extension ShortcutSettingsModel {
    /// Pure row transform; the model argument is the state at apply time
    /// (conflict checks read curated assignments and sequences from it).
    typealias BindingTableTransform = @MainActor ([Summary], ShortcutSettingsModel) throws -> [Summary]

    private func bindingRows(modeName: String, kind: CustomBindingKind) -> [Summary] {
        modeName == mainModeId ? customBindings(kind: kind) : modeSummaries(modeName: modeName, kind: kind)
    }

    private func submitBindingTableEdit(
        modeName: String,
        kind: CustomBindingKind,
        onSaved: (() -> Void)? = nil,
        transform: @escaping BindingTableTransform,
    ) {
        do {
            _ = try transform(bindingRows(modeName: modeName, kind: kind), self)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        errorMessage = nil
        enqueueBindingTableEdit(modeName: modeName, kind: kind, onSaved: onSaved, transform: transform)
    }

    private func enqueueBindingTableEdit(
        modeName: String,
        kind: CustomBindingKind,
        onSaved: (() -> Void)?,
        transform: @escaping BindingTableTransform,
    ) {
        let tableKey = kind.rawValue
        let title = modeName == mainModeId ? "custom shortcuts" : "mode shortcuts"
        enqueueSettingsSave(ids: ["mode.\(modeName).\(tableKey)"], title: title, retry: { [weak self] in
            guard let self else { return }
            self.enqueueBindingTableEdit(modeName: modeName, kind: kind, onSaved: onSaved, transform: transform)
        }) { [self] in
            let current = bindingRows(modeName: modeName, kind: kind)
            let updated = try transform(current, self).sorted { $0.notation < $1.notation }
            try validateNoEquivalentNotations(updated)
            let currentCommands = Dictionary(
                current.map { ($0.notation, $0.command) },
                uniquingKeysWith: { first, _ in first },
            )
            let assignments = Dictionary(
                updated.filter { currentCommands[$0.notation] != $0.command }.map { ($0.notation, $0.command) },
                uniquingKeysWith: { first, _ in first },
            )
            let removingNotations = Set(current.map(\.notation)).subtracting(updated.map(\.notation))
            guard !assignments.isEmpty || !removingNotations.isEmpty else {
                // Already applied (a retry after the write landed, or an
                // edit that changed nothing): resync and report success.
                reload()
                onSaved?()
                return
            }
            let targetUrl = try configAccess.edit { currentText in
                updateCustomBindingConfig(in: currentText, modeName: modeName, tableKey: tableKey,
                    assignments: assignments, removingNotations: removingNotations)
            }
            guard try await configAccess.reload(targetUrl) else {
                throw shortcutSettingsError("Saved \(title), but could not reload the config.")
            }
            reload()
            onSaved?()
        }
    }

    /// Equivalent spellings of one chord (`hyper-a` vs
    /// `alt-ctrl-cmd-shift-a`) must never reach the file together: the
    /// config parser keeps only one and reports a redeclaration. Conflict
    /// checks already reject creating such a pair; this is the last guard
    /// before the dictionary building below.
    private func validateNoEquivalentNotations(_ rows: [Summary]) throws {
        var seen: [String: String] = [:]
        for row in rows {
            let canonical = canonicalBindingNotation(row.notation)
            if let other = seen[canonical], other != row.notation {
                throw shortcutSettingsError("'\(other)' and '\(row.notation)' are the same shortcut; keep only one.")
            }
            if seen[canonical] != nil {
                throw shortcutSettingsError("'\(row.notation)' is listed twice; keep only one.")
            }
            seen[canonical] = row.notation
        }
    }

    // MARK: Transforms

    private func addingBinding(
        _ rows: [Summary], notation: String, command: String, modeName: String, kind: CustomBindingKind,
    ) throws -> [Summary] {
        if let existing = rows.first(where: { canonicalBindingNotation($0.notation) == canonicalBindingNotation(notation) }) {
            if existing.command == command { return rows }
            throw shortcutSettingsError(conflictMessage(notation: notation, modeName: modeName, kind: kind, rows: rows)
                ?? "'\(notation)' is already used.")
        }
        if let conflict = conflictMessage(notation: notation, modeName: modeName, kind: kind, rows: rows) {
            throw shortcutSettingsError(conflict)
        }
        let prefix = kind == .chord ? "binding" : "tap"
        return rows + [Summary(id: "\(prefix):\(notation)", notation: notation, command: command)]
    }

    private func renamingBinding(
        _ rows: [Summary], from summary: Summary, to notation: String, modeName: String, kind: CustomBindingKind,
    ) throws -> [Summary] {
        guard let index = rows.firstIndex(where: { $0.notation == summary.notation }) else {
            // Already renamed by the attempt being retried.
            if rows.contains(where: { $0.notation == notation }) { return rows }
            throw shortcutSettingsError("'\(summary.notation)' no longer exists.")
        }
        if notation == summary.notation { return rows }
        if let conflict = conflictMessage(notation: notation, modeName: modeName, kind: kind, rows: rows, excluding: summary.notation) {
            throw shortcutSettingsError(conflict)
        }
        var updated = rows
        let prefix = kind == .chord ? "binding" : "tap"
        updated[index] = Summary(id: "\(prefix):\(notation)", notation: notation, command: rows[index].command)
        return updated
    }

    private func replacingBindingCommand(_ rows: [Summary], summary: Summary, command: String) throws -> [Summary] {
        guard let index = rows.firstIndex(where: { $0.notation == summary.notation }) else {
            throw shortcutSettingsError("'\(summary.notation)' no longer exists.")
        }
        var updated = rows
        updated[index] = Summary(id: summary.id, notation: summary.notation, command: command)
        return updated
    }

    /// Why `notation` cannot be taken in this mode's table, or nil. Checks
    /// the table itself, and for chords everything else that answers to the
    /// same keys: curated actions and workspace bindings in the main mode,
    /// and sequences (a bare key that starts a sequence cannot also be a
    /// chord) in any mode. Comparisons are canonical, so `hyper-a` blocks
    /// `alt-ctrl-cmd-shift-a` and vice versa.
    private func conflictMessage(
        notation: String, modeName: String, kind: CustomBindingKind, rows: [Summary], excluding excludedNotation: String? = nil,
    ) -> String? {
        let canonical = canonicalBindingNotation(notation)
        func isExcluded(_ other: String) -> Bool {
            excludedNotation.map { canonicalBindingNotation($0) == canonicalBindingNotation(other) } ?? false
        }
        if rows.contains(where: { canonicalBindingNotation($0.notation) == canonical && !isExcluded($0.notation) }) {
            return modeName == mainModeId
                ? "'\(notation)' is already used by another custom shortcut."
                : "'\(notation)' is already used in mode \(modeName)."
        }
        guard kind == .chord else { return nil }
        if modeName == mainModeId {
            if let actionId = assignments.first(where: { canonicalBindingNotation($0.value) == canonical })?.key,
               let title = actionsById[actionId]?.title {
                return "'\(notation)' is already used by \(title)."
            }
            // Workspace switch/move bindings and any other main-mode chord
            // that is not a custom row.
            let rowNotations = Set(rows.map { canonicalBindingNotation($0.notation) })
            if let binding = config.modes[mainModeId]?.bindings.values.first(where: {
                canonicalBindingNotation($0.descriptionWithKeyNotation) == canonical
                    && !rowNotations.contains(canonicalBindingNotation($0.descriptionWithKeyNotation))
                    && !isExcluded($0.descriptionWithKeyNotation)
            }) {
                return "'\(notation)' is already used by '\(binding.commands.prettyDescription)'."
            }
        }
        if let sequence = config.modes[modeName]?.sequenceBindings.values.first(where: {
            $0.descriptionWithKeyNotation == notation
                || canonical == $0.descriptionWithKeyNotation.split(separator: "-").first.map(String.init)
        }) {
            return "'\(notation)' starts the sequence '\(sequence.descriptionWithKeyNotation)'"
                + (modeName == mainModeId ? "." : " in mode \(modeName).")
        }
        return nil
    }

    /// Trims and validates a command script, reporting through
    /// `errorMessage` and returning nil when it does not parse.
    private func validatedCommandScript(
        _ command: String, emptyMessage: String = "Record a shortcut and enter a command first.",
    ) -> String? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorMessage = emptyMessage
            return nil
        }
        guard configCommandScriptParses(trimmed) else {
            errorMessage = "That command does not parse: \(trimmed)"
            return nil
        }
        return trimmed
    }
}
