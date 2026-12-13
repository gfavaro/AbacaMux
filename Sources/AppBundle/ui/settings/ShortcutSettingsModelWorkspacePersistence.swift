import Common
import Foundation

extension ShortcutSettingsModel {
    func setWorkspaceOverrideNotation(_ notation: String?, workspaceName: String, kind: WorkspaceShortcutKind) {
        if let conflict = notation.flatMap({ customWorkspaceConflict(for: $0) }) {
            errorMessage = "'\((notation ?? ""))' is already used by custom binding: \(conflict)"
            reload()
            return
        }

        workspaceOverrides = workspaceOverrides.map { current in
            guard current.workspaceName == workspaceName else { return current }
            var updated = current
            switch kind {
                case .switchTo: updated.switchNotation = notation
                case .moveTo: updated.moveNotation = notation
            }
            return updated
        }
        persistBindings(assignments)
    }

    func renderedManagedAssignments(from updatedAssignments: [String: String]) throws -> [String: String] {
        var generatedPairs: [(notation: String, command: String)] = updatedAssignments.compactMap { actionId, notation in
            guard let action = actionsById[actionId] else { return nil }
            return (notation, action.canonicalCommand)
        }

        let overrideMap = Dictionary(uniqueKeysWithValues: workspaceOverrides.map { ($0.workspaceName, $0) })
        for workspaceName in workspaceNumbers {
            if let notation = overrideMap[workspaceName]?.switchNotation ?? workspacePatternNotation(for: .switchTo, workspaceName: workspaceName) {
                generatedPairs.append((notation, workspaceCommand(workspaceName, kind: .switchTo)))
            }
            if let notation = overrideMap[workspaceName]?.moveNotation ?? workspacePatternNotation(for: .moveTo, workspaceName: workspaceName) {
                generatedPairs.append((notation, workspaceCommand(workspaceName, kind: .moveTo)))
            }
        }

        var renderedAssignments: [String: String] = [:]
        var renderedByCanonicalNotation: [String: (notation: String, command: String)] = [:]
        for pair in generatedPairs {
            let canonical = canonicalBindingNotation(pair.notation)
            if let existing = renderedByCanonicalNotation[canonical], existing.command != pair.command {
                throw shortcutSettingsError("'\(pair.notation)' is assigned to both '\(existing.command)' and '\(pair.command)'")
            }
            if renderedByCanonicalNotation[canonical] == nil {
                renderedByCanonicalNotation[canonical] = pair
                renderedAssignments[pair.notation] = pair.command
            }
        }

        if let mainModeBindings = config.modes[mainModeId]?.bindings.values {
            for binding in mainModeBindings {
                let command = binding.commands.prettyDescription
                if managedCommands.contains(command) {
                    continue
                }
                let notation = binding.descriptionWithKeyNotation
                if let candidate = renderedByCanonicalNotation[canonicalBindingNotation(notation)],
                   candidate.command != command {
                    throw shortcutSettingsError("'\(notation)' is already used by custom binding: \(command)")
                }
            }
        }
        return renderedAssignments
    }

    func customWorkspaceConflict(for notation: String) -> String? {
        let commandForNotation = config.modes[mainModeId]?.bindings.values
            .first(where: { canonicalBindingNotation($0.descriptionWithKeyNotation) == canonicalBindingNotation(notation) })?
            .commands.prettyDescription
        guard let commandForNotation else { return nil }
        return managedCommands.contains(commandForNotation) ? nil : commandForNotation
    }
}
