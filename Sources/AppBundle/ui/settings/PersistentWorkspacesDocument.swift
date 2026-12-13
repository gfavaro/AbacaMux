import Common
import Foundation
import TOMLKit

/// Editing `persistent-workspaces` in the configuration text, for the
/// placement-rule pin offer in Settings \u{2192} Automation \u{2192} Rules.
/// Placement rules are only stable on a named persistent workspace; the
/// doctor warning for numeric/dynamic targets stays, and creating such a
/// rule asks first. There is no map UI: it silently created numeric
/// placement rules that doctor then warned about.
enum PersistentWorkspacesDocument {
    static func persistentNames(in text: String) -> [String] {
        (try? TOMLTable(string: text))?["persistent-workspaces"]?.array?.compactMap(\.string) ?? []
    }

    /// Adds one named workspace to `persistent-workspaces`, appended after the
    /// existing entries so their order is preserved. Already-listed and invalid
    /// names leave the text untouched: pinning an invalid name would make the
    /// config fail to reload, so callers gate on `WorkspaceName.parse` and this
    /// stays a safe no-op if they do not.
    static func pinning(name: String, in text: String) -> String {
        let existing = persistentNames(in: text)
        guard WorkspaceName.parse(name).getOrNil() != nil, !existing.contains(name) else { return text }
        return applyingSettingsConfigEdits([persistentEdit(existing + [name])], to: text)
    }

    /// Keeps workspaces 1 to `count` available. This keeps the slots
    /// available; a numeric rule target is still a display position
    /// (ADR-017), not a fixed workspace, and doctor still warns.
    static func pinning(upTo count: Int, in text: String) -> String {
        guard count >= 1 else { return text }
        let existing = persistentNames(in: text)
        let numbers = Set(existing.compactMap(Int.init)).union(1...count).sorted().map(String.init)
        let names = numbers + existing.filter { Int($0) == nil }
        guard names != existing else { return text }
        return applyingSettingsConfigEdits([persistentEdit(names)], to: text)
    }

    private static func persistentEdit(_ names: [String]) -> SettingsConfigEdit {
        SettingsConfigEdit(section: nil, key: "persistent-workspaces",
                           renderedValue: "[" + names.map(settingsQuotedString).joined(separator: ", ") + "]")
    }
}
