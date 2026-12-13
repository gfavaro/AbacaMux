import SwiftUI

/// One cancelable debounce per field; accepted writes belong to SettingsSaveQueue.
private struct SettingsAutosaveKey<Value: Equatable>: Equatable {
    let value: Value
    let enabled: Bool
}

private struct SettingsAutosaveModifier<Value: Equatable>: ViewModifier {
    let value: Value
    let enabled: Bool
    let commit: () -> Void
    func body(content: Content) -> some View {
        content
            .task(id: SettingsAutosaveKey(value: value, enabled: enabled)) {
                guard enabled else { return }
                do { try await Task.sleep(for: .milliseconds(650)) }
                catch { return }
                guard !Task.isCancelled else { return }
                commit()
            }
            .onDisappear { if enabled { commit() } }
    }
}

extension View {
    func settingsAutosave<Value: Equatable>(value: Value, enabled: Bool = true, commit: @escaping () -> Void) -> some View {
        modifier(SettingsAutosaveModifier(value: value, enabled: enabled, commit: commit))
    }

    /// Commit a text field when it loses focus, like SettingsTextField.
    /// No onDisappear commit: a row removed by deletion must not
    /// re-save the value it was showing.
    func settingsCommitOnBlur(_ commit: @escaping () -> Void) -> some View {
        modifier(SettingsCommitOnBlurModifier(commit: commit))
    }
}

private struct SettingsCommitOnBlurModifier: ViewModifier {
    let commit: () -> Void
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focused($isFocused)
            .onChange(of: isFocused) { _, focused in
                if !focused { commit() }
            }
    }
}
