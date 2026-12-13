import Foundation

/// One entry of a `[workspace-sidebar.<table>]` table; a nil value removes it. The key is quoted
/// because workspace names may contain dots, which a TOML path would split.
private func workspaceSidebarEntryEdit(table: String, key: String, value: String?) -> SettingsConfigEdit {
    SettingsConfigEdit(
        section: "workspace-sidebar.\(table)",
        key: settingsQuotedString(key),
        renderedValue: value.map(settingsQuotedString),
    )
}

func workspaceSidebarLabelEdit(workspaceName: String, label: String?) -> SettingsConfigEdit {
    workspaceSidebarEntryEdit(table: "workspace-labels", key: workspaceName, value: label)
}

@MainActor
func persistWorkspaceSidebarLabel(workspaceName: String, label: String?) throws {
    try persistWorkspaceSidebarEdit(workspaceSidebarLabelEdit(workspaceName: workspaceName, label: label))
}

@MainActor
private func persistWorkspaceSidebarEdit(_ edit: SettingsConfigEdit) throws {
    try ConfigFileStore.edit(at: preferredEditableConfigUrl()) { applyingSettingsConfigEdits([edit], to: $0) }
}
