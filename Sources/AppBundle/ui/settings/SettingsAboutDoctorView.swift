import AppKit
import Common
import SwiftUI

/// "Version 0.7.0 (2026121408) · abc1234", dropping the parts a build
/// does not carry (debug builds have no linked build info).
func aboutVersionLine(version: String, build: String?, commit: String) -> String {
    var line = "Version \(version)"
    if let build, !build.isEmpty { line += " (\(build))" }
    if commit != "SNAPSHOT" { line += " · \(commit)" }
    return line
}

/// About & Doctor pane: identity and diagnostics, promoted out of
/// General's Advanced disclosure (where Diagnostics and Activity used
/// to hide). No settings live here, so no TOML key backs this pane.
struct SettingsAboutDoctorPane: View {
    var body: some View {
        SettingsScrollView {
            SettingsSection("About") {
                HStack(spacing: SpacingToken.m) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                        Text("AbacaMux").font(.title3.weight(.semibold))
                        Text(aboutVersionLine(
                            version: winMuxAppVersion,
                            build: Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                            commit: gitShortHash))
                            .font(.callout).foregroundStyle(.secondary)
                        Text(supportsScopedWindowControlGrant ? "Mapa-first tiling window manager. Window control (System & App Protection Override) is the only permission it needs; the Mapa is schematic, never screen capture." : "Mapa-first tiling window manager. Accessibility is the only permission it needs; the Mapa is schematic, never screen capture.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
            }
            SettingsSection("Doctor") {
                HStack {
                    VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                        Text("Diagnostics")
                        Text("Permissions, displays and tiling state, with a button to copy the report for a bug report. The same report prints from a terminal with winmuxx doctor.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Diagnostics…") { DiagnosticsWindowController.shared.show() }
                }
            }
            SettingsActivitySection()
        }
        .navigationTitle("About & Doctor")
    }
}
