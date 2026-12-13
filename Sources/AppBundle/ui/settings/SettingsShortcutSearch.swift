import Foundation

/// Whether the Custom or Modes sections below the curated list have a row
/// matching `query`, using the same notation/command filter those sections
/// render with. The "No matching shortcuts" placeholder must consult this
/// as well as the curated sections, or it claims no matches while custom
/// or mode rows are on screen.
@MainActor
func shortcutSearchHasCustomOrModeMatches(query: String, model: ShortcutSettingsModel) -> Bool {
    guard !query.isEmpty else { return false }
    func matches(_ rows: [ShortcutSettingsModel.Summary]) -> Bool {
        rows.contains {
            $0.notation.localizedCaseInsensitiveContains(query) || $0.command.localizedCaseInsensitiveContains(query)
        }
    }
    if matches(model.customBindings(kind: .chord)) || matches(model.customBindings(kind: .tap)) {
        return true
    }
    return model.modeInfos().contains { matches($0.chords) || matches($0.taps) || matches($0.sequences) }
}

func filteredShortcutSections(
    _ sections: [ShortcutSettingsModel.Section], assignments: [String: String], query: String,
) -> [ShortcutSettingsModel.Section] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return sections }
    return sections.compactMap { section in
        let actions = section.actions.filter { action in
            [action.title, action.subtitle ?? "", action.commandScript, action.canonicalCommand, assignments[action.id] ?? ""]
                .contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        return actions.isEmpty ? nil : .init(id: section.id, category: section.category, title: section.title, summary: section.summary, actions: actions)
    }
}
