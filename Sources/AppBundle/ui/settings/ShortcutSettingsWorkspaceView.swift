import AppKit
import Common
import MASShortcut
import SwiftUI

struct WorkspaceShortcutSectionView: View {
    var model: ShortcutSettingsModel
    @State private var showsOverrides = false

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            WorkspaceShortcutSummary()
            DisclosureGroup("Customize workspace shortcuts", isExpanded: $showsOverrides) {
                Menu("Apply paired shortcut preset") {
                    Button("Control to go, Control + Shift to send") {
                        model.applyPairedWorkspaceShortcuts(base: .control)
                    }
                    Button("Control + Option to go, add Shift to send") {
                        model.applyPairedWorkspaceShortcuts(base: [.control, .option])
                    }
                }
                Text("Presets change the numbered workspace patterns. Custom overrides stay in place.")
                    .font(.callout).foregroundStyle(.secondary)
                WorkspacePatternRow(model: model, kind: .switchTo)
                Divider()
                WorkspacePatternRow(model: model, kind: .moveTo)
                Divider()
                WorkspaceOverridesGrid(model: model)
                    .padding(.top, SpacingToken.s)
            }
            .font(.body.weight(.medium))
        }
        .padding(.vertical, SpacingToken.xs)
    }
}

@MainActor
private struct WorkspaceShortcutSummary: View {
    var body: some View {
        let targets = menuWorkspaceTargets()
        let _ = TrayMenuModel.shared.shortcutRegistrationRevision
        let bindings = ActionMenuBindings(mode: activeMode.flatMap { config.modes[$0] })
        if targets.isEmpty {
            Text("No workspaces.").foregroundStyle(.secondary)
        } else {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    Text("Workspace")
                    Text("Go to Workspace")
                    Text("Send Window To")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                ForEach(targets, id: \.workspace.name) { row in
                    GridRow {
                        VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                            Text(menuWorkspaceTitle(row.workspace))
                            Text(row.workspace.workspaceMonitor.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        keycaps(["workspace", row.target], bindings: bindings)
                        keycaps(["move-node-to-workspace", row.target], bindings: bindings)
                    }
                }
            }
        }
    }

    private func keycaps(_ args: [String], bindings: ActionMenuBindings) -> some View {
        let hints: [String] = if case .cmd(let command) = parseCommand(args) {
            bindings.entries.filter { $0.commands.count == 1 && $0.commands[0].equals(command) }.map(shortcutHintText)
        } else { [] }
        return Text(hints.isEmpty ? "—" : hints.joined(separator: ", "))
            .font(.system(.callout, design: .monospaced))
            .padding(.horizontal, SpacingToken.xs)
            .padding(.vertical, SpacingToken.xs)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            .accessibilityLabel(hints.isEmpty ? "No shortcut assigned" : hints.joined(separator: ", "))
    }
}

private struct WorkspacePatternRow: View {
    var model: ShortcutSettingsModel
    let kind: ShortcutSettingsModel.WorkspaceShortcutKind

    var body: some View {
        HStack(spacing: SpacingToken.m) {
            VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                Text(kind == .switchTo ? "Go to Workspace" : "Send Window To")
                Text(kind.subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: SpacingToken.l)
            WorkspaceModifierMenu(model: model, kind: kind)
            Text(model.workspacePatternDisplay(for: kind))
                .font(.system(.body, design: .monospaced))
                .frame(width: 74, alignment: .trailing)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, SpacingToken.xs)
    }
}

private struct WorkspaceModifierMenu: View {
    var model: ShortcutSettingsModel
    let kind: ShortcutSettingsModel.WorkspaceShortcutKind

    private let modifiers: [(String, NSEvent.ModifierFlags)] = [
        ("Control", .control),
        ("Option", .option),
        ("Command", .command),
        ("Shift", .shift),
    ]

    var body: some View {
        Menu {
            ForEach(modifiers, id: \.0) { label, modifier in
                Toggle(label, isOn: Binding(
                    get: { model.workspacePatternIncludesModifier(modifier, kind: kind) },
                    set: { model.setWorkspacePatternModifier(modifier, enabled: $0, kind: kind) }
                ))
            }
        } label: {
            Text("Modifiers")
        }
        .menuStyle(.borderedButton)
        .controlSize(.regular)
        .frame(width: 94)
    }
}

private struct WorkspaceOverridesGrid: View {
    var model: ShortcutSettingsModel

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Workspace").foregroundStyle(.secondary)
                Text("Switch").foregroundStyle(.secondary)
                Text("Move").foregroundStyle(.secondary)
            }
            .font(.callout)

            ForEach(model.workspaceNumbers, id: \.self) { workspaceName in
                GridRow {
                    Text(workspaceTitle(workspaceDisplayName(workspaceName)))
                        .frame(minWidth: 78, alignment: .leading)
                    WorkspaceOverrideRecorder(model: model, workspaceName: workspaceName, kind: .switchTo)
                    WorkspaceOverrideRecorder(model: model, workspaceName: workspaceName, kind: .moveTo)
                }
            }
        }
    }
}

private struct WorkspaceOverrideRecorder: View {
    var model: ShortcutSettingsModel
    let workspaceName: String
    let kind: ShortcutSettingsModel.WorkspaceShortcutKind

    var body: some View {
        ShortcutRecorderView(
            title: "\(kind.title) workspace \(workspaceName) shortcut",
            shortcut: Binding(
                get: { model.workspaceOverrideShortcutValue(workspaceName: workspaceName, kind: kind) },
                set: { model.setWorkspaceOverrideShortcutValue($0, workspaceName: workspaceName, kind: kind) }
            ),
            onChange: { _ in }
        )
        .frame(width: 150, height: 28)
    }
}


struct WorkspaceGestureSettings: View {
    var model: ShortcutSettingsModel
    @SettingsDraft("workspace-swipe.enabled", load: { config.workspaceSwipe.enabled }) private var enabled: Bool
    @SettingsDraft("workspace-swipe.axis", load: { config.workspaceSwipe.axis.rawValue }) private var axis: String
    @SettingsDraft("workspace-swipe.sensitivity", load: { Int((config.workspaceSwipe.sensitivity * 100).rounded()) }) private var sensitivityPercent: Int

    var body: some View {
        if config.labsScrollingMinimapEnabled {
            gesturePicker
        } else {
            Text("Workspace swipes are part of the experimental Scrolling + minimap Labs feature, which is off. Enable it in Settings \u{2192} Windows & Layout \u{2192} Labs.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var gesturePicker: some View {
        SettingsPicker(.workspaceSwipes, selection: Binding(get: { enabled ? axis : "off" }, set: apply),
                       help: "Labs, experimental. Horizontal (the default) leaves bottom-to-top for the Mapa; left and right always pan columns in Scrolling when workspace gestures are enabled.") {
            Text("Off").tag("off")
            Text("Vertical").tag("vertical")
            Text("Horizontal").tag("horizontal")
        } onChange: {}
        if enabled {
            SettingsStepper(.workspaceSwipeSensitivity, value: $sensitivityPercent, range: 50...200,
                            help: "How easily a three-finger swipe commits: 100% is the calibrated default; higher commits with less travel or a slower flick, lower needs a longer swipe. The Mapa and Scrolling-strip swipes share the same thresholds.",
                            unit: "%") {
                persistSettingsConfig(section: "workspace-swipe", key: "sensitivity",
                    renderedValue: String(format: "%.2f", Double(sensitivityPercent) / 100), model: model)
            }
        }
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(DockWorkspaceSwipeSource.shared.status)
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private func apply(_ selection: String) {
        enabled = selection != "off"
        var edits = [SettingsConfigEdit(section: "workspace-swipe", key: "enabled", renderedValue: String(enabled))]
        if enabled {
            axis = selection
            edits.append(.init(section: "workspace-swipe", key: "axis", renderedValue: settingsQuotedString(axis)))
        }
        persistSettingsConfigEdits(edits, model: model)
    }
}

/// Mapa (mapa-first overview) settings: rename shortcut and opening gesture.
struct MapaSettings: View {
    var model: ShortcutSettingsModel
    @SettingsDraft("mapa.rename-shortcut", load: { config.mapa.renameShortcut }) private var renameShortcut: String
    @SettingsDraft("mapa.gesture", load: { config.mapa.gesture.rawValue }) private var gesture: String

    var body: some View {
        SettingsTextField("Mapa rename shortcut", id: "mapa.rename-shortcut", text: $renameShortcut,
            help: "Renames the selected workspace inside the Mapa, for example cmd-r or cmd-shift-r. F2 and double-clicking the name always work.",
            validate: { MapaShortcut.parse($0) == nil ? "Use modifiers cmd/ctrl/alt/shift plus one key, for example cmd-r." : nil }) {
            persistSettingsConfig(section: "mapa", key: "rename-shortcut",
                renderedValue: settingsQuotedString(renameShortcut.lowercased()), model: model)
        }
        SettingsPicker(.mapaGesture, selection: $gesture,
                       help: "Three-finger swipe that opens the Mapa. Vertical is bottom-to-top, like Mission Control; keep workspace swipes on the other axis.") {
            Text("Off").tag("off")
            Text("Vertical (bottom-to-top)").tag("vertical")
            Text("Horizontal").tag("horizontal")
        } onChange: {
            persistSettingsConfig(section: "mapa", key: "gesture",
                renderedValue: settingsQuotedString(gesture), model: model)
        }
    }
}
