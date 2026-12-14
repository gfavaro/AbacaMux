import SwiftUI

struct SettingsConfigurationView: View {
    var model: ShortcutSettingsModel
    var onNavigate: (SettingsSidebarItem) -> Void = { _ in }
    private enum Section: String, CaseIterable { case editor, changed, reference }
    @State private var section: Section = .editor
    @Environment(\.settingsSearchTarget) private var searchTarget
    var body: some View {
        VStack(spacing: SpacingToken.m) {
            Picker("Configuration section", selection: $section) {
                Text("Editor").tag(Section.editor)
                Text("Changed from defaults").tag(Section.changed)
                Text("Reference").tag(Section.reference)
            }
            .pickerStyle(.segmented).padding(.horizontal, SpacingToken.xl)
            switch section {
                case .editor: ShortcutAdvancedView(model: model)
                case .changed: SettingsChangedFromDefaultsView(model: model)
                case .reference: ShortcutConfigurationReferenceView(onNavigate: onNavigate)
            }
        }
        .onChange(of: searchTarget, initial: true) {
            // TOML-only controls (docs/SETTINGS_TIERING.md) live here now.
            if let id = searchTarget?.id, SettingsControl(rawValue: id)?.referenceSectionID != nil {
                section = .reference
            }
        }
    }
}
