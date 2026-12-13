import AppKit
import SwiftUI

/// Accent for Mapa selection/current markers: the shared chrome accent
/// (`accent-color` config, else the system accent) — the same color the
/// borders, tab pills and hover bar draw with.
@MainActor
var mapaAccentColor: Color { Color(nsColor: winMuxAccentColor) }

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
        field.font = .systemFont(ofSize: TypographyToken.title)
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

struct MapaView: View {
    @Bindable var model: MapaModel
    let onActivate: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void
    let onRename: @MainActor (String, String) -> Void
    @FocusState private var renameFocused: Bool

    var body: some View {
        let filtered = model.filteredCards
        VStack(spacing: SpacingToken.l) {
            HStack(spacing: SpacingToken.m) {
                MapaSearchField(text: $model.query) { command in
                    switch command {
                    case .left: model.move(dx: -1, dy: 0)
                    case .right: model.move(dx: 1, dy: 0)
                    case .up: model.move(dx: 0, dy: -1)
                    case .down: model.move(dx: 0, dy: 1)
                    case .activate: onActivate()
                    case .dismiss: onDismiss()
                    case .cycleTile(let backwards): model.cycleTile(backwards: backwards)
                    }
                }
                .frame(maxWidth: 520)
                Spacer()
                Text("←→↑↓ select · ↩ open · tab window · ⌘R rename · esc close")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if filtered.isEmpty {
                Spacer()
                Text(model.cards.isEmpty ? "No workspaces" : "No matching workspaces or windows for \u{201C}\(model.query)\u{201D}")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: SpacingToken.xl) {
                        ForEach(mapaCardsByMonitor(filtered), id: \.monitorKey) { group in
                            VStack(alignment: .leading, spacing: SpacingToken.s) {
                                if !group.monitorName.isEmpty {
                                    Text(group.monitorName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .textCase(.uppercase)
                                }
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300, maximum: 420), spacing: SpacingToken.l)],
                                          alignment: .leading, spacing: SpacingToken.l) {
                                    ForEach(group.cards) { card in
                                        cardView(card, selected: model.selectedCard?.id == card.id)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.bottom, SpacingToken.l)
                }
            }
        }
        .padding(SpacingToken.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(model.openingProgress)
        .scaleEffect(0.965 + 0.035 * model.openingProgress)
        .offset(y: (1 - model.openingProgress) * 18)
        .background { OverlaySurface(cornerRadius: 0) }
        .modifier(OverlayAppearance())
        .onGeometryChange(for: Int.self) { proxy in
            max(1, Int((proxy.size.width - 48) / 316))
        } action: { columns in
            if model.columns != columns { model.columns = columns }
        }
    }

    @ViewBuilder
    private func cardView(_ card: MapaWorkspaceCard, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            HStack(spacing: SpacingToken.s) {
                Circle()
                    .fill(card.isFocused ? mapaAccentColor : Color.secondary.opacity(0.35))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                if model.renamingCardId == card.id {
                    TextField("Workspace name", text: $model.renameText)
                        .textFieldStyle(.roundedBorder)
                        .focused($renameFocused)
                        .onSubmit { commitRename(card) }
                        .onExitCommand { model.renamingCardId = nil }
                        .onAppear { renameFocused = true }
                } else {
                    Text(card.displayName)
                        .font(.system(size: TypographyToken.title, weight: .semibold))
                        .lineLimit(1)
                        .help("Double-click to rename")
                        .onTapGesture(count: 2) { beginRename(card) }
                    Button {
                        beginRename(card)
                    } label: {
                        Image(systemName: "pencil").font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Rename workspace (⌘R or F2)")
                    .accessibilityLabel("Rename \(card.displayName)")
                }
                Spacer()
                Text("\(card.tiles.count) \(card.tiles.count == 1 ? "window" : "windows")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            schematic(card, selected: selected)
                .frame(height: 170)
        }
        .padding(SpacingToken.m)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .fill(Color.primary.opacity(selected ? GlassToken.fillActive : GlassToken.fillResting))
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .strokeBorder(selected ? mapaAccentColor : Color.primary.opacity(GlassToken.cardStroke),
                              lineWidth: selected ? 2 : StrokeToken.hairline)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            model.select(cardId: card.id)
            onActivate()
        }
        .onTapGesture {
            model.select(cardId: card.id)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(workspaceTitle(card.displayName)), \(card.tiles.count) windows\(card.isFocused ? ", current" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The schematic: window rectangles at their real relative geometry,
    /// icon + title inside, state as ring/opacity/badges. No thumbnails.
    private func schematic(_ card: MapaWorkspaceCard, selected: Bool) -> some View {
        GeometryReader { proxy in
            let fallback = mapaFallbackUnitFrames(count: card.tiles.count)
            ZStack {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(Color.primary.opacity(GlassToken.fillFaint))
                if card.tiles.isEmpty {
                    Text("Empty").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(card.tiles.enumerated()), id: \.element.id) { index, tile in
                    let unit = tile.unitFrame ?? fallback[index]
                    let frame = CGRect(x: unit.minX * proxy.size.width + 2,
                                       y: unit.minY * proxy.size.height + 2,
                                       width: max(24, unit.width * proxy.size.width - 4),
                                       height: max(20, unit.height * proxy.size.height - 4))
                    tileView(tile, in: frame, cardSelected: selected)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    private func tileView(_ tile: MapaWindowTile, in frame: CGRect, cardSelected: Bool) -> some View {
        let isEnterTarget = cardSelected && model.enterTile?.id == tile.id
        return VStack(spacing: SpacingToken.xxs) {
            if let icon = tile.icon {
                Image(nsImage: icon).resizable()
                    .frame(width: min(36, max(16, frame.height * 0.4)),
                           height: min(36, max(16, frame.height * 0.4)))
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "macwindow").accessibilityHidden(true)
            }
            if frame.height > 52 {
                Text(tile.title)
                    .font(.system(size: TypographyToken.footnote))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
            }
            HStack(spacing: SpacingToken.xs) {
                if tile.isFloating { badge("floating") }
                if tile.isMinimized { badge("minimized") }
                if tile.tabCount > 1 { badge("\(tile.tabCount) tabs") }
            }
        }
        .padding(SpacingToken.xs)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(tile.isFocused ? GlassToken.fillHover : GlassToken.fillResting))
                .shadow(color: .black.opacity(tile.isFloating ? ShadowToken.resting.opacity : 0),
                        radius: ShadowToken.resting.radius, y: ShadowToken.resting.y)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .strokeBorder(isEnterTarget || tile.isFocused ? mapaAccentColor : Color.primary.opacity(GlassToken.borderOpacity),
                              lineWidth: isEnterTarget ? 2 : StrokeToken.hairline)
        }
        .opacity(tile.isMinimized ? 0.55 : 1)
        .accessibilityLabel("\(tile.appName): \(tile.title)\(tile.isFocused ? ", focused" : "")\(tile.isMinimized ? ", minimized" : "")")
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: TypographyToken.caption))
            .padding(.horizontal, SpacingToken.xs)
            .background(Capsule().fill(Color.primary.opacity(GlassToken.fillActive)))
    }

    private func beginRename(_ card: MapaWorkspaceCard) {
        model.select(cardId: card.id)
        model.renameText = card.displayName
        model.renamingCardId = card.id
    }

    private func commitRename(_ card: MapaWorkspaceCard) {
        let name = model.renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        model.renamingCardId = nil
        guard !name.isEmpty, name != card.displayName else { return }
        onRename(card.id, name)
        if let index = model.cards.firstIndex(where: { $0.id == card.id }) {
            model.cards[index].displayName = name
        }
    }
}
