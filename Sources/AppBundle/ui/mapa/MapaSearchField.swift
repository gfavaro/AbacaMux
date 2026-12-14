import AppKit
import SwiftUI

enum MapaSearchCommand: Equatable {
    case left, right, up, down, activate, dismiss, cycleTile(backwards: Bool)
}

/// Search field for the Mapa: typing filters (the fused palette), arrows
/// move over the card grid, Tab cycles windows inside the selected card.
struct MapaSearchField: NSViewRepresentable {
    @Binding var text: String
    let onCommand: @MainActor (MapaSearchCommand) -> Void

    func makeNSView(context: Context) -> NativeSearchField {
        let field = NativeSearchField()
        field.setAccessibilityHelp("Type to filter workspaces and windows. Arrow keys select a workspace. Tab selects a window. Return opens it. Escape closes the Mapa.")
        field.font = .systemFont(ofSize: TypographyToken.headline)
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.recentsAutosaveName = nil
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searchChanged(_:))
        field.onAttach = { [weak field, weak coordinator = context.coordinator] in
            if let field { coordinator?.scheduleFocus(field) }
        }
        return field
    }

    func updateNSView(_ field: NativeSearchField, context: Context) {
        context.coordinator.parent = self
        field.placeholderString = "Search workspaces and windows…"
        field.setAccessibilityLabel("Search workspaces and windows")
        let appearance: NSAppearance.Name = context.environment.colorScheme == .dark ? .darkAqua : .aqua
        if field.appearance?.name != appearance { field.appearance = NSAppearance(named: appearance) }
        if !overlayHasMarkedText(field.currentEditor()), field.stringValue != text { field.stringValue = text }
        context.coordinator.scheduleFocus(field)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    static func dismantleNSView(_ field: NativeSearchField, coordinator: Coordinator) {
        coordinator.isAttached = false
        field.onAttach = nil
        field.delegate = nil
        field.target = nil
    }

    @MainActor final class Coordinator: SearchFieldCoordinatorBase<MapaSearchCommand> {
        var parent: MapaSearchField
        private var focusScheduled = false

        init(parent: MapaSearchField) { self.parent = parent }

        func scheduleFocus(_ field: NSSearchField) {
            guard !didFocus, !focusScheduled, isAttached else { return }
            focusScheduled = true
            DispatchQueue.main.async { [weak self, weak field] in
                guard let self else { return }
                self.focusScheduled = false
                guard self.isAttached, !self.didFocus, let field,
                      let window = field.window, window.isVisible else { return }
                self.didFocus = window.makeFirstResponder(field)
            }
        }

        override func shouldApplyText(_ field: NSSearchField) -> Bool {
            isAttached && !overlayHasMarkedText(field.currentEditor())
        }

        override func applyText(_ string: String) { parent.text = string }

        override func command(for selector: Selector) -> MapaSearchCommand? {
            switch selector {
            case #selector(NSResponder.moveLeft(_:)): return .left
            case #selector(NSResponder.moveRight(_:)): return .right
            case #selector(NSResponder.moveUp(_:)): return .up
            case #selector(NSResponder.moveDown(_:)): return .down
            case #selector(NSResponder.insertNewline(_:)): return .activate
            case #selector(NSResponder.cancelOperation(_:)): return .dismiss
            case #selector(NSResponder.insertTab(_:)): return .cycleTile(backwards: false)
            case #selector(NSResponder.insertBacktab(_:)): return .cycleTile(backwards: true)
            default: return nil
            }
        }

        override func perform(_ command: MapaSearchCommand) { parent.onCommand(command) }
    }
}

