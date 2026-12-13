import Foundation
import TOMLKit

private struct ConfigurationMigrationError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Compatibility import only: the runtime has no minimum-count setting.
/// The resulting explicit names are the complete workspace retention policy.
@MainActor
func migratingLegacyMinimumWorkspaceCount(in text: String) throws -> String {
    let table = try TOMLTable(string: text)
    guard let raw = table["minimum-workspace-count"] else { return text }
    guard let count = raw.int, count >= 0, count <= 4096 else {
        throw ConfigurationMigrationError(message: "Replace minimum-workspace-count with persistent-workspaces. Automatic migration supports integer counts from 0 to 4096.")
    }
    var result = removeSettingsConfigValue(in: text, section: nil, key: "minimum-workspace-count")
    guard try TOMLTable(string: result)["minimum-workspace-count"] == nil else {
        throw ConfigurationMigrationError(message: "Could not remove the legacy minimum-workspace-count key. Replace it with persistent-workspaces.")
    }
    let parsed = parseConfig(result) // The checked legacy key cannot recurse again.
    guard parsed.errors.isEmpty else {
        throw ConfigurationMigrationError(message: parsed.errors.map(\.description).joined(separator: "\n"))
    }
    var names = Array(parsed.config.persistentWorkspaces)
    var reserved = Set(names)
    var number = 1
    while names.count < count {
        let name = String(number)
        if reserved.insert(name).inserted { names.append(name) }
        number += 1
    }
    if names != Array(parsed.config.persistentWorkspaces) {
        result = updateSettingsScalarConfig(in: result, section: nil, key: "config-version", renderedValue: "2")
        result = updateSettingsScalarConfig(in: result, section: nil, key: "persistent-workspaces",
            renderedValue: "[" + names.map(settingsQuotedString).joined(separator: ", ") + "]")
    }
    return result
}

/// Keys AbacaMux no longer reads. Each either accepted only one value or was an alias, so
/// dropping them changes nothing; `use-liquid-glass` becomes `chrome-style` unless that is set.
func removingRetiredConfigKeys(in text: String) throws -> String {
    var result = text
    let table = try TOMLTable(string: result)
    for key in ["after-login-command", "non-empty-workspaces-root-containers-layout-on-startup",
                "indent-for-nested-containers-with-the-same-orientation"] where table[key] != nil {
        result = removeSettingsConfigValue(in: result, section: nil, key: key)
    }
    if let sidebar = table["workspace-sidebar"]?.table, let glass = sidebar["use-liquid-glass"]?.bool {
        result = removeSettingsConfigValue(in: result, section: "workspace-sidebar", key: "use-liquid-glass")
        if sidebar["chrome-style"] == nil {
            result = updateSettingsScalarConfig(in: result, section: "workspace-sidebar", key: "chrome-style",
                renderedValue: settingsQuotedString((glass ? ChromeStyle.liquidGlass : .solid).rawValue))
        }
    }
    // These options now have fixed behavior. Remove them before parsing so existing
    // user configuration remains loadable after the parser stops accepting them.
    let retiredPaths: Set<[String]> = [
        ["focus-follows-mouse-dwell"], ["drag-stack-layout"], ["tab-group-padding"],
        ["master", "ultrawide-mains"], ["master", "stack-layout"], ["window-tabs", "style"], ["hover-bar", "enabled"],
        ["workspace-swipe", "reverse-direction"], ["workspace-swipe", "animation-duration-ms"],
        ["workspace-overview", "three-finger-up"],
        ["workspace-sidebar", "hover-open-delay-ms"], ["workspace-sidebar", "menu-bar-reserve-height"],
        ["workspace-sidebar", "show-status-pills"], ["workspace-sidebar", "project-deletion-action"],
        ["shortcuts-preset"],
        ["workspace-sidebar", "project-labels"], ["workspace-sidebar", "project-colors"],
        ["window-tabs", "double-sided-windows"],
        ["workspace-sidebar", "appearance"], ["workspace-sidebar", "background"],
        ["dimming", "inactive-windows"],
    ]
    for statement in settingsTomlStatements(result.components(separatedBy: "\n")) {
        guard let path = statement.keyPath,
              // A retired table (project-labels/project-colors) also retires
              // every entry under it, however it was spelled.
              retiredPaths.contains(where: { path.starts(with: $0) })
                || path.last == "single-window-alignment" else { continue }
        let fullyQualifiedKey = path.map(settingsQuotedString).joined(separator: ".")
        result = removeSettingsConfigValue(in: result, section: nil, key: fullyQualifiedKey)
    }

    // Retired tables spelled as headers ([workspace-sidebar.project-labels])
    // leave an empty header behind once their entries are gone; drop it too,
    // or the parser would still see the retired key as an empty table.
    do {
        let lines = result.components(separatedBy: "\n")
        let statements = settingsTomlStatements(lines)
        let headerLines = Set(statements.compactMap { statement -> Int? in
            guard let header = statement.headerPath,
                  retiredPaths.contains(where: { header.starts(with: $0) }) else { return nil }
            return statement.start
        })
        if !headerLines.isEmpty {
            result = lines.enumerated().filter { !headerLines.contains($0.offset) }.map(\.element).joined(separator: "\n")
        }
    }

    // The hover bar is fixed on, and three-finger up/down now switches workspaces instead of
    // opening the overview, so these former tables are no longer recognized.
    for table in ["hover-bar", "workspace-overview"] {
        let lines = result.components(separatedBy: "\n")
        let statements = settingsTomlStatements(lines)
        guard !statements.contains(where: { $0.keyPath?.first == table }) else { continue }
        let headerLines = Set(statements.filter { $0.headerPath == [table] }.map(\.start))
        result = lines.enumerated().filter { !headerLines.contains($0.offset) }.map(\.element).joined(separator: "\n")
    }
    return result
}

/// Import legacy preferences only when TOML does not already choose a value.
/// After the validated, backed-up write succeeds, removing the old keys prevents
/// a later TOML deletion from resurrecting an obsolete preference on next launch.
@MainActor
func migrateLegacyConfiguration(at url: URL, defaults: UserDefaults = .standard) throws {
    // `doubleSidedWindows` is only deleted: its feature was removed, so the
    // old preference must not be imported into TOML.
    let keys = ["doubleSidedWindows", "menuBarIndicator", "iconAppearance"]
    let indicator = defaults.string(forKey: keys[1]).flatMap(MenuBarIndicator.init(rawValue:))
    let icon = defaults.string(forKey: keys[2]).flatMap(MenuBarIconAppearance.init(rawValue:))
    try ConfigFileStore.edit(at: url) { current in
        var result = try migratingLegacyMinimumWorkspaceCount(in: removingRetiredConfigKeys(in: current))
        let table = try TOMLTable(string: result)
        if table["menu-bar"]?.table?["indicator"] == nil, let indicator {
            result = updateSettingsScalarConfig(in: result, section: "menu-bar", key: "indicator",
                renderedValue: settingsQuotedString(indicator.rawValue))
        }
        if table["menu-bar"]?.table?["icon-appearance"] == nil, let icon {
            result = updateSettingsScalarConfig(in: result, section: "menu-bar", key: "icon-appearance",
                renderedValue: settingsQuotedString(icon.rawValue))
        }
        return result
    }
    for key in keys { defaults.removeObject(forKey: key) }
}
