import Common
import SwiftUI

struct ShortcutGeneralSettingsView: View, SettingsPersisting {
    var model: ShortcutSettingsModel
    var displays: SettingsDisplaysModel
    var settingsModel: ShortcutSettingsModel { model }
    @Environment(\.settingsSearchTarget) private var searchTarget
    @State private var showsAdvanced = false
    var onConfiguration: () -> Void = {}
    @SettingsDraft("start-at-login", load: { config.startAtLogin }) private var startAtLogin: Bool
    @SettingsDraft("noop-beep", load: { config.noopBeep }) private var noopBeep: Bool
    @SettingsDraft("auto-reload-config", load: { config.autoReloadConfig }) private var autoReloadConfig: Bool

    @SettingsDraft("start-workspaces-on-main-monitor", load: { config.startWorkspacesOnMainMonitor }) private var startWorkspacesOnMain: Bool
    @SettingsDraft("switch-pill", load: { config.switchPill }) private var switchPill: SwitchPillMode
    @SettingsDraft("switch-pill-position", load: { config.switchPillPosition }) private var switchPillPosition: SwitchPillPosition
    @SettingsDraft("switch-pill-size", load: { config.switchPillSize }) private var switchPillSize: SwitchPillSize

    var body: some View {
        SettingsScrollView {
            FirstRunWelcomeView()
            SettingsSection("Setup Check") {
                SetupCheckView()
            }
            SettingsSection("Window management") {
                let enabled = TrayMenuModel.shared.isEnabled
                HStack {
                    Text(enabled ? "Window management is on" : "Window management is paused")
                    Spacer()
                    Button(enabled ? "Pause Window Management" : "Resume Window Management") { toggleManagement() }
                }
                SettingsToggle(.startAtLogin, isOn: $startAtLogin, help: "Launch AbacaMux after you sign in.") {
                    persistRootBool("start-at-login", startAtLogin)
                }
            }
            SettingsSection("Workspace switch pill") {
                SettingsPicker(.switchPill, selection: $switchPill,
                               help: "Briefly show workspace app icons on the display that changed after a keyboard, gesture, CLI or app-activation switch. Mapa and menu switches never show it; window titles are never shown.") {
                    Text("Icons").tag(SwitchPillMode.icons)
                    Text("Off").tag(SwitchPillMode.off)
                } onChange: { persistRootString("switch-pill", switchPill.rawValue) }
                if switchPill == .icons {
                    SettingsPicker(.switchPillPosition, selection: $switchPillPosition,
                                   help: "Anchor the pill to the bottom or top of the changed display, clear of the Dock and notch.") {
                        Text("Bottom").tag(SwitchPillPosition.bottom)
                        Text("Top").tag(SwitchPillPosition.top)
                    } onChange: { persistRootString("switch-pill-position", switchPillPosition.rawValue) }
                    SettingsPicker(.switchPillSize, selection: $switchPillSize,
                                   help: "Size of the switch pill: small, medium (the default) or large. Icons, workspace name and padding scale together.") {
                        Text("Small").tag(SwitchPillSize.small)
                        Text("Medium").tag(SwitchPillSize.medium)
                        Text("Large").tag(SwitchPillSize.large)
                    } onChange: { persistRootString("switch-pill-size", switchPillSize.rawValue) }
                }
            }
            DisclosureGroup("Advanced and diagnostics", isExpanded: $showsAdvanced) {
                SettingsToggle(.noopBeep, isOn: $noopBeep, help: "Beep when a shortcut finds nothing to do, like focus with no neighbouring window.") {
                    persistRootBool("noop-beep", noopBeep)
                }
                SettingsToggle(.startWorkspacesOnMain, isOn: $startWorkspacesOnMain, help: "Start existing workspaces on the main display. Takes effect at next launch.") {
                    persistRootBool("start-workspaces-on-main-monitor", startWorkspacesOnMain)
                }
                SettingsSection("Configuration") {
                    SettingsToggle(.autoReloadConfig, isOn: $autoReloadConfig, help: "Apply valid edits saved from another editor automatically.") {
                        persistRootBool("auto-reload-config", autoReloadConfig)
                    }
                }
                SettingsSection("Troubleshooting") {
                    HStack {
                        VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                            Text("Diagnostics")
                            Text("Permissions, displays and tiling state, with a button to copy the report for a bug report.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Diagnostics…") { DiagnosticsWindowController.shared.show() }
                    }
                }
                SettingsActivitySection()
            }
            SettingsDisplaysView(model: model, displays: displays, onGeneral: {}, embedded: true)
        }
        .navigationTitle("General")
        .onChange(of: searchTarget, initial: true) {
            if let id = searchTarget?.id, ["noop-beep", "start-workspaces-on-main-monitor", "auto-reload-config"].contains(id) {
                showsAdvanced = true
            }
        }
    }

    private func toggleManagement() {
        guard case .cmd(let command) = parseCommand(["enable", "toggle"]),
              let token = RunSessionGuard.isServerEnabled(orIsEnableCommand: command) else { return }
        Task { @MainActor in
            await runUnattendedLightSession(.menuBarButton, token, shouldSchedulePostRefresh: true) {
                let result = try await [command].runCmdSeq(.defaultEnv, .emptyStdin)
                showShortcutFailure("Window management", result)
            }
        }
    }

}
