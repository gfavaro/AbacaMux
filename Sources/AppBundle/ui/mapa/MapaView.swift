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

/// Reorganize callbacks the panel wires to live-tree mutations.
struct MapaActions {
    var moveWindow: @MainActor (UInt32, Int, MapaDropTarget) -> Void = { _, _, _ in }
    var moveWindowToNewWorkspace: @MainActor (UInt32, Int) -> Void = { _, _ in }
    var reorder: @MainActor (String, String?) -> Void = { _, _ in }
    var create: @MainActor () -> Void = {}
    var close: @MainActor (String) -> Void = { _ in }
    var undo: @MainActor () -> Void = {}
}

private struct MapaCardFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private struct MapaTileFrame: Equatable {
    let cardId: String
    let frame: CGRect
}

private struct MapaTileFramesKey: PreferenceKey {
    static let defaultValue: [UInt32: MapaTileFrame] = [:]
    static func reduce(value: inout [UInt32: MapaTileFrame], nextValue: () -> [UInt32: MapaTileFrame]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Frame of the dashed "+" ghost card, a drop target while dragging a
/// window: dropping there creates a new workspace holding it.
private struct MapaNewWorkspaceFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

struct MapaView: View {
    @Bindable var model: MapaModel
    let onActivate: @MainActor () -> Void
    let onDismiss: @MainActor () -> Void
    let onRename: @MainActor (String, String) -> Void
    var actions = MapaActions()
    @FocusState private var renameFocused: Bool
    @State private var cardFrames: [String: CGRect] = [:]
    @State private var tileFrames: [UInt32: MapaTileFrame] = [:]
    @State private var newWorkspaceFrame: CGRect?
    @State private var draggingWindow: (tile: MapaWindowTile, cardId: String, location: CGPoint)?
    @State private var draggingCard: (cardId: String, location: CGPoint)?

    private var orderedCardFrames: [(id: String, frame: CGRect)] {
        model.filteredCards.compactMap { card in cardFrames[card.id].map { (card.id, $0) } }
    }

    private var dropDestination: MapaWindowDropDestination? {
        guard let draggingWindow else { return nil }
        return mapaWindowDropDestination(
            at: draggingWindow.location,
            cardFrames: orderedCardFrames,
            tileFrames: tileFrames.map { (id: $0.key, cardId: $0.value.cardId, frame: $0.value.frame) },
            newWorkspaceFrame: model.query.isEmpty ? newWorkspaceFrame : nil)
    }

    private var dropTarget: MapaDropTarget? {
        if case .workspace(let target) = dropDestination { return target }
        return nil
    }

    private var isNewWorkspaceDropTarget: Bool { dropDestination == .newWorkspace }

    private var reorderTarget: (targetId: String, placeAfter: Bool)? {
        guard let draggingCard else { return nil }
        return mapaReorderTarget(at: draggingCard.location,
                                 cardFrames: orderedCardFrames,
                                 draggingId: draggingCard.cardId)
    }

    var body: some View {
        let filtered = model.filteredCards
        ZStack(alignment: .topLeading) {
            VStack(spacing: SpacingToken.l) {
                header
                if let status = model.statusMessage {
                    statusBar(status)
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
                            if model.query.isEmpty {
                                ghostCard
                            }
                        }
                        .padding(.bottom, SpacingToken.l)
                    }
                }
            }
            dragPreview
        }
        .coordinateSpace(name: "mapa")
        .onPreferenceChange(MapaCardFramesKey.self) { cardFrames = $0 }
        .onPreferenceChange(MapaTileFramesKey.self) { tileFrames = $0 }
        .onPreferenceChange(MapaNewWorkspaceFrameKey.self) { newWorkspaceFrame = $0 }
        // Background stays fullscreen; content starts below the visible
        // frame's top (menu bar / notch on a notched MacBook, menu bar
        // only on an external display).
        .padding(.horizontal, SpacingToken.xxl)
        .padding(.bottom, SpacingToken.xxl)
        .padding(.top, SpacingToken.xxl + model.topContentInset)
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

    private var header: some View {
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
            Button {
                actions.create()
            } label: {
                Label("New workspace", systemImage: "plus")
            }
            .help("Create a workspace (⌘N)")
            if let undoDescription = model.undoDescription {
                Button {
                    actions.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .help("Undo \(undoDescription) (⌘Z)")
            }
            Spacer()
            Text("←→↑↓ select · ↩ open · tab window · ⌘R rename · drag reorganizes (onto + = new workspace) · ⇧←→ reorder · ⌥←→ move window (past last card = new) · ⌘N new · ⌘⌫ close · ⌘Z undo · esc close")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func statusBar(_ status: String) -> some View {
        HStack(spacing: SpacingToken.m) {
            Text(status).font(.callout)
            Spacer()
            if let confirmId = model.confirmCloseCardId {
                Button("Close workspace", role: .destructive) { actions.close(confirmId) }
                Button("Cancel") {
                    model.confirmCloseCardId = nil
                    model.statusMessage = nil
                }
            }
        }
        .padding(SpacingToken.m)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(GlassToken.fillActive))
        }
    }

    private var ghostCard: some View {
        Button {
            actions.create()
        } label: {
            VStack(spacing: SpacingToken.s) {
                Image(systemName: "plus").font(.title2)
                Text(isNewWorkspaceDropTarget ? "Drop to create workspace" : "New workspace")
                    .font(.callout.weight(.semibold))
                Text(isNewWorkspaceDropTarget ? "The dragged window moves into it" : "⌘N · or drop a window here")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: 300, height: 120)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isNewWorkspaceDropTarget ? mapaAccentColor : .secondary)
        .background {
            if isNewWorkspaceDropTarget {
                RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                    .fill(mapaAccentColor.opacity(0.18))
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: isNewWorkspaceDropTarget ? 2 : 1,
                                                  dash: isNewWorkspaceDropTarget ? [] : [6, 5]))
                .foregroundStyle(isNewWorkspaceDropTarget ? mapaAccentColor : Color.primary.opacity(0.3))
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MapaNewWorkspaceFrameKey.self,
                                       value: proxy.frame(in: .named("mapa")))
            }
        }
        .help("Create a workspace (⌘N), or drop a dragged window here to create one holding it")
        .accessibilityLabel("Create a new workspace, or drop a window here to create one holding it")
    }

    /// Floating chip + intent-zone preview in miniature while dragging.
    @ViewBuilder
    private var dragPreview: some View {
        if let draggingWindow {
            if isNewWorkspaceDropTarget, let ghostFrame = newWorkspaceFrame {
                RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                    .fill(mapaAccentColor.opacity(0.18))
                    .overlay {
                        RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                            .strokeBorder(mapaAccentColor, lineWidth: 2)
                    }
                    .frame(width: ghostFrame.width, height: ghostFrame.height)
                    .position(x: ghostFrame.midX, y: ghostFrame.midY)
                    .allowsHitTesting(false)
            }
            if let target = dropTarget, target.cardId != draggingWindow.cardId || target.tileId != draggingWindow.tile.id,
               let tileId = target.tileId, let zone = target.zone,
               let tileFrame = tileFrames[tileId]?.frame,
               let zoneFrame = mapaIntentZoneFrame(zone, in: tileFrame) {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(mapaAccentColor.opacity(0.35))
                    .overlay {
                        RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                            .strokeBorder(mapaAccentColor, lineWidth: 2)
                    }
                    .frame(width: zoneFrame.width, height: zoneFrame.height)
                    .position(x: zoneFrame.midX, y: zoneFrame.midY)
                    .allowsHitTesting(false)
            }
            dragChip(
                title: draggingWindow.tile.tabCount > 1
                    ? "\(draggingWindow.tile.appName) · \(draggingWindow.tile.tabCount) tabs"
                    : draggingWindow.tile.title,
                subtitle: isNewWorkspaceDropTarget ? "New workspace · window moves into it"
                    : dropTarget.map { target in
                        let name = model.cards.first(where: { $0.id == target.cardId })?.displayName ?? target.cardId
                        return "\(target.label) · \(name)"
                    },
                location: draggingWindow.location)
        } else if let draggingCard {
            dragChip(
                title: model.cards.first(where: { $0.id == draggingCard.cardId })?.displayName ?? draggingCard.cardId,
                subtitle: reorderTarget.map { target in
                    let name = model.cards.first(where: { $0.id == target.targetId })?.displayName ?? target.targetId
                    return target.placeAfter ? "After \(name)" : "Before \(name)"
                },
                location: draggingCard.location)
        }
    }

    private func dragChip(title: String, subtitle: String?, location: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1)
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, SpacingToken.m)
        .padding(.vertical, SpacingToken.s)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(GlassToken.fillActive))
                .shadow(radius: 8, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .strokeBorder(mapaAccentColor, lineWidth: 1.5)
        }
        .frame(maxWidth: 280, alignment: .leading)
        .position(x: location.x + 90, y: location.y + 28)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func cardView(_ card: MapaWorkspaceCard, selected: Bool) -> some View {
        let isDropCard = draggingWindow != nil && dropTarget?.cardId == card.id
        let isReorderTarget = reorderTarget?.targetId == card.id
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            cardHeader(card)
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
                .strokeBorder(isDropCard || isReorderTarget ? mapaAccentColor
                              : selected ? mapaAccentColor : Color.primary.opacity(GlassToken.cardStroke),
                              lineWidth: isDropCard || isReorderTarget || selected ? 2 : StrokeToken.hairline)
        }
        .overlay(alignment: reorderTarget?.placeAfter == true ? .trailing : .leading) {
            if isReorderTarget {
                RoundedRectangle(cornerRadius: 2)
                    .fill(mapaAccentColor)
                    .frame(width: 4)
                    .padding(.vertical, SpacingToken.s)
            }
        }
        .opacity(draggingCard?.cardId == card.id ? 0.55 : 1)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MapaCardFramesKey.self,
                                       value: [card.id: proxy.frame(in: .named("mapa"))])
            }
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
        .accessibilityAction(named: "Rename") { beginRename(card) }
        .accessibilityAction(named: "Move earlier") { actions.reorder(card.id, previousCardId(of: card.id)) }
        .accessibilityAction(named: "Close workspace") { actions.close(card.id) }
    }

    private func previousCardId(of cardId: String) -> String? {
        let ids = model.cards.map(\.id)
        guard let index = ids.firstIndex(of: cardId), index > 0 else { return cardId }
        return ids[index - 1]
    }

    private func cardHeader(_ card: MapaWorkspaceCard) -> some View {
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
                    .help("Double-click to rename · drag to reorder")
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
            Button {
                actions.close(card.id)
            } label: {
                Image(systemName: "xmark").font(.caption)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(card.tiles.isEmpty ? "Close workspace" : "Close workspace (windows move to the neighbor)")
            .accessibilityLabel("Close \(card.displayName)")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .named("mapa"))
                .onChanged { value in
                    guard model.renamingCardId == nil else { return }
                    draggingCard = (card.id, value.location)
                    model.select(cardId: card.id)
                }
                .onEnded { value in
                    defer { draggingCard = nil }
                    guard let target = mapaReorderTarget(at: value.location,
                                                         cardFrames: orderedCardFrames,
                                                         draggingId: card.id)
                    else { return }
                    let ids = model.filteredCards.map(\.id)
                    let beforeId: String? = if target.placeAfter {
                        ids.firstIndex(of: target.targetId).flatMap {
                            ids.indices.contains($0 + 1) ? ids[$0 + 1] : nil
                        }
                    } else {
                        target.targetId
                    }
                    if beforeId != card.id {
                        actions.reorder(card.id, beforeId)
                    }
                })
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
                    tileView(tile, in: frame, card: card, cardSelected: selected)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }
            }
        }
    }

    private func tileView(_ tile: MapaWindowTile, in frame: CGRect, card: MapaWorkspaceCard, cardSelected: Bool) -> some View {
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
        .opacity(tile.isMinimized ? 0.55 : draggingWindow?.tile.id == tile.id ? 0.55 : 1)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MapaTileFramesKey.self,
                                       value: [tile.id: MapaTileFrame(cardId: card.id,
                                                                      frame: proxy.frame(in: .named("mapa")))])
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.select(cardId: card.id)
            model.selectedTileId = tile.id
        }
        .gesture(
            DragGesture(minimumDistance: 6, coordinateSpace: .named("mapa"))
                .onChanged { value in
                    guard !tile.isMinimized else { return }
                    draggingWindow = (tile, card.id, value.location)
                    model.select(cardId: card.id)
                    model.selectedTileId = tile.id
                }
                .onEnded { value in
                    defer { draggingWindow = nil }
                    guard !tile.isMinimized,
                          let destination = mapaWindowDropDestination(
                              at: value.location,
                              cardFrames: orderedCardFrames,
                              tileFrames: tileFrames.map { (id: $0.key, cardId: $0.value.cardId, frame: $0.value.frame) },
                              newWorkspaceFrame: model.query.isEmpty ? newWorkspaceFrame : nil)
                    else { return }
                    switch destination {
                        case .newWorkspace:
                            actions.moveWindowToNewWorkspace(tile.id, tile.tabCount)
                        case .workspace(let target):
                            guard target.cardId != card.id || (target.tileId != nil && target.tileId != tile.id)
                            else { return }
                            actions.moveWindow(tile.id, tile.tabCount, target)
                    }
                })
        .help(tile.isMinimized ? "Minimized window" : "Drag to another workspace, or onto + for a new one · Tab selects, ⌥arrows move")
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
