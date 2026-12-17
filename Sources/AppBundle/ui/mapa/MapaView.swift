import AppKit
import Common
import SwiftUI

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
    /// Last intent zone shown, for hysteresis at zone boundaries.
    @State private var previousDropZone: (tileId: UInt32, zone: WindowDropZone)?
    @State private var monitorFrames: [String: CGRect] = [:]

    private var orderedCardFrames: [(id: String, frame: CGRect)] {
        model.filteredCards.compactMap { card in cardFrames[card.id].map { (card.id, $0) } }
    }

    private var dropDestination: MapaWindowDropDestination? {
        guard let draggingWindow else { return nil }
        return mapaWindowDropDestination(
            at: draggingWindow.location,
            cardFrames: orderedCardFrames,
            tileFrames: tileFrames.map { (id: $0.key, cardId: $0.value.cardId, frame: $0.value.frame) },
            // No ghost while filtering, and none if its display group
            // is not on screen (a stale frame must not resolve drops).
            newWorkspaceFrame: model.query.isEmpty
                && model.cards.contains { $0.monitorKey == ghostMonitorKey }
                ? newWorkspaceFrame : nil)
    }

    private var dropTarget: MapaDropTarget? {
        guard case .workspace(let target) = dropDestination else { return nil }
        // Hysteresis: keep the shown intent until the pointer clearly
        // leaves its zone, so the ghost does not flicker on a boundary.
        if let draggingWindow, let tileId = target.tileId, target.zone != nil,
           let previous = previousDropZone, previous.tileId == tileId,
           let tileFrame = tileFrames[tileId]?.frame,
           let zone = mapaIntentZone(at: draggingWindow.location, in: tileFrame, previous: previous.zone) {
            return MapaDropTarget(cardId: target.cardId, tileId: tileId, zone: zone)
        }
        return target
    }

    private var isNewWorkspaceDropTarget: Bool { dropDestination == .newWorkspace }

    /// Display group carrying the "+" ghost (the main display; see
    /// mapaGhostMonitorKey). Falls back to the first card's group when
    /// monitor info has not loaded, so the ghost still shows once.
    private var ghostMonitorKey: String? {
        mapaGhostMonitorKey(monitors: model.monitors) ?? model.cards.first?.monitorKey
    }

    /// Display group whose header the dragged card is over, when it is
    /// not the card's own display: dropping there shows it on that
    /// display instead of reordering.
    private var monitorDropTarget: MapaMonitorInfo? {
        guard let draggingCard,
              let card = model.cards.first(where: { $0.id == draggingCard.cardId })
        else { return nil }
        return model.monitors.first { monitor in
            monitor.key != card.monitorKey
                && monitorFrames[monitor.key]?.contains(draggingCard.location) == true
        }
    }

    /// Card on another display under the dragged card: dropping swaps
    /// the two workspaces between displays instead of reordering.
    private var cardSwapTarget: MapaWorkspaceCard? {
        guard let draggingCard,
              let targetId = mapaCardSwapTarget(at: draggingCard.location,
                                                cardFrames: orderedCardFrames,
                                                cards: model.cards,
                                                draggingId: draggingCard.cardId)
        else { return nil }
        return model.cards.first { $0.id == targetId }
    }

    private var reorderTarget: (targetId: String, placeAfter: Bool)? {
        if cardSwapTarget != nil { return nil }
        guard let draggingCard else { return nil }
        return mapaReorderTarget(at: draggingCard.location,
                                 cardFrames: orderedCardFrames,
                                 draggingId: draggingCard.cardId)
    }

    var body: some View {
        let filtered = model.filteredCards
        ZStack(alignment: .topLeading) {
            VStack(spacing: SpacingToken.m) {
                header
                selectionBar
                if let status = model.statusMessage {
                    statusBar(status)
                }
                if filtered.isEmpty {
                    Spacer()
                    Text(model.cards.isEmpty ? "No workspaces" : "No matching workspaces or windows for \u{201C}\(model.query)\u{201D}")
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    ScrollViewReader { scrollProxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: SpacingToken.l) {
                                ForEach(mapaCardsByMonitor(filtered), id: \.monitorKey) { group in
                                    VStack(alignment: .leading, spacing: SpacingToken.s) {
                                        if !group.monitorName.isEmpty {
                                            monitorGroupHeader(group)
                                        }
                                        // Card width follows this display's
                                        // aspect ratio at the fixed row
                                        // height; the ghost matches its group.
                                        let cardWidth = model.cardWidth(monitorKey: group.monitorKey)
                                        LazyVGrid(columns: [GridItem(.adaptive(minimum: cardWidth, maximum: cardWidth), spacing: SpacingToken.m)],
                                                  alignment: .leading, spacing: SpacingToken.m) {
                                            ForEach(group.cards) { card in
                                                cardView(card, selected: model.selectedCard?.id == card.id,
                                                         width: cardWidth)
                                                    .id(card.id)
                                            }
                                            // One ghost, in the main display's
                                            // group only — never under a non-main
                                            // group, where it read as creating
                                            // there while creating on the focused
                                            // display. Hidden while filtering.
                                            if model.query.isEmpty, group.monitorKey == ghostMonitorKey {
                                                ghostCard(monitorKey: group.monitorKey, width: cardWidth)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.bottom, SpacingToken.m)
                        }
                        // Keep the selected card on screen: keyboard
                        // navigation and a just-created card (selected,
                        // rename open) must never land below the fold.
                        // No anchor means the smallest scroll that shows it.
                        .onChange(of: model.selectedCard?.id) { _, cardId in
                            if let cardId { scrollProxy.scrollTo(cardId) }
                        }
                        .onChange(of: model.renamingCardId) { _, cardId in
                            if let cardId { scrollProxy.scrollTo(cardId) }
                        }
                    }
                }
            }
            dragPreview
        }
        .coordinateSpace(name: "mapa")
        .onPreferenceChange(MapaCardFramesKey.self) { cardFrames = $0 }
        .onPreferenceChange(MapaTileFramesKey.self) { tileFrames = $0 }
        .onPreferenceChange(MapaNewWorkspaceFrameKey.self) { newWorkspaceFrame = $0 }
        .onPreferenceChange(MapaMonitorFramesKey.self) { monitorFrames = $0 }
        // Background stays fullscreen; content starts below the visible
        // frame's top (menu bar / notch on a notched MacBook, menu bar
        // only on an external display).
        .padding(.horizontal, SpacingToken.l)
        .padding(.bottom, SpacingToken.l)
        .padding(.top, SpacingToken.l + model.topContentInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(model.openingProgress)
        .scaleEffect(0.965 + 0.035 * model.openingProgress)
        .offset(y: (1 - model.openingProgress) * 18)
        .background { OverlaySurface(cornerRadius: 0) }
        .modifier(OverlayAppearance())
        .onGeometryChange(for: CGFloat.self) { proxy in
            max(0, proxy.size.width - 32)
        } action: { contentWidth in
            if model.contentWidth != contentWidth { model.contentWidth = contentWidth }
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
                actions.create(.headerButton)
            } label: {
                Label("New workspace", systemImage: "plus")
            }
            .help("Create a workspace on the main display")
            if let undoDescription = model.undoDescription {
                Button {
                    actions.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .help("Undo \(undoDescription) (⌘Z)")
            }
            Spacer()
            Text("←→↑↓ select · ↩ open · tab window · ⌘R rename · drag reorganizes (onto + = new, onto display name = show there, onto a card on another display = swap displays) · ⇧←→ reorder · ⌥←→ move window · ⌘⌥←→ show on display · ⌘N new · ⌘⌫ close · ⌘Z undo · esc")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    /// Fixed-height line naming the current selection in full: the
    /// Tab-selected/searched window's complete title (tiles truncate),
    /// else the selected workspace and its display. Always present, so
    /// nothing below shifts when the selection changes.
    private var selectionBar: some View {
        HStack(spacing: SpacingToken.s) {
            if let tile = model.enterTile {
                Image(systemName: "macwindow").foregroundStyle(.secondary)
                Text("\(tile.appName) — \(tile.title)")
                    .lineLimit(1).truncationMode(.tail)
                    .help("\(tile.appName): \(tile.title)")
            } else if let card = model.selectedCard {
                Circle()
                    .fill(card.isFocused ? mapaAccentColor : Color.secondary.opacity(0.35))
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(selectionSummary(card))
                    .lineLimit(1).truncationMode(.tail)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.callout)
        .frame(height: 20)
        .accessibilityHidden(model.enterTile == nil)
    }

    private func selectionSummary(_ card: MapaWorkspaceCard) -> String {
        let count = card.tiles.reduce(0) { $0 + $1.allMemberIds.count }
        let windows = pluralizedCount(count, "window")
        guard model.monitors.count > 1, !card.monitorName.isEmpty else {
            return "\(card.displayName) · \(windows)"
        }
        return "\(card.displayName) · \(card.monitorName) · \(windows)"
    }

    /// Display group header; while a card drags, other displays' headers
    /// become drop targets ("show this workspace here") and say so.
    private func monitorGroupHeader(
        _ group: (monitorKey: String, monitorName: String, cards: [MapaWorkspaceCard])
    ) -> some View {
        let isTarget = monitorDropTarget?.key == group.monitorKey
        let draggingOtherCard = draggingCard != nil && !isTarget
            && model.cards.first(where: { $0.id == draggingCard?.cardId })?.monitorKey != group.monitorKey
        return HStack(spacing: SpacingToken.s) {
            Image(systemName: "display").font(.caption)
            Text(group.monitorName)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
            if isTarget || draggingOtherCard {
                Text(isTarget ? "Release to show here" : "Drop a card here to show it on this display")
                    .font(.caption)
            }
            Spacer()
        }
        .foregroundStyle(isTarget ? mapaAccentColor : .secondary)
        .padding(.horizontal, SpacingToken.s)
        .frame(minHeight: 24)
        .background {
            if isTarget || draggingOtherCard {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(mapaAccentColor.opacity(isTarget ? 0.18 : 0.06))
            }
        }
        .overlay {
            if isTarget {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .strokeBorder(mapaAccentColor, lineWidth: 1.5)
            }
        }
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: MapaMonitorFramesKey.self,
                                       value: [group.monitorKey: proxy.frame(in: .named("mapa"))])
            }
        }
        .accessibilityLabel("Display \(group.monitorName)")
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
        .padding(SpacingToken.s)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(Color.primary.opacity(GlassToken.fillActive))
        }
    }

    private func ghostCard(monitorKey: String, width: CGFloat) -> some View {
        Button {
            actions.create(.ghost(monitorKey: monitorKey))
        } label: {
            VStack(spacing: SpacingToken.s) {
                Image(systemName: "plus").font(.title2)
                Text(isNewWorkspaceDropTarget ? "Drop to create workspace" : "New workspace")
                    .font(.callout.weight(.semibold))
                Text(isNewWorkspaceDropTarget ? "The dragged window moves into it" : "On the main display · or drop a window here")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(width: width, height: mapaCardHeight)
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
        .help("Create a workspace on the main display, or drop a dragged window here to create one holding it")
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
            if let target = dropTarget, target.cardId != draggingWindow.cardId || target.tileId != draggingWindow.tile.id {
                dropGhost(target: target, draggingWindow: draggingWindow)
            }
            dragChip(
                title: draggingWindow.tile.tabCount > 1
                    ? "\(draggingWindow.tile.appName) · \(pluralizedCount(draggingWindow.tile.tabCount, "tab"))"
                    : draggingWindow.tile.title,
                subtitle: isNewWorkspaceDropTarget ? "New workspace · window moves into it"
                    : dropTarget.map { target in
                        let name = model.cards.first(where: { $0.id == target.cardId })?.displayName ?? target.cardId
                        let targetTile = model.cards.first(where: { $0.id == target.cardId })?
                            .tiles.first(where: { $0.allMemberIds.contains(target.tileId ?? 0) })
                        let appendsOnly = draggingWindow.tile.isFloating
                            || (draggingWindow.tile.tabCount > 1 && target.zone == .tab)
                            || targetTile?.isMinimized == true
                        return "\(appendsOnly ? "Move here" : target.label) · \(name)"
                    },
                location: draggingWindow.location)
        } else if let draggingCard {
            dragChip(
                title: model.cards.first(where: { $0.id == draggingCard.cardId })?.displayName ?? draggingCard.cardId,
                subtitle: monitorDropTarget.map { "Show on \($0.name)" }
                    ?? cardSwapTarget.map { target in
                        let mine = model.cards.first(where: { $0.id == draggingCard.cardId })
                        return "Swap displays with \(target.displayName) · it moves to \(mine?.monitorName ?? "your display")"
                    }
                    ?? reorderTarget.map { target in
                    let name = model.cards.first(where: { $0.id == target.targetId })?.displayName ?? target.targetId
                    return target.placeAfter ? "After \(name)" : "Before \(name)"
                },
                location: draggingCard.location)
        }
    }

    /// Exact-geometry drop ghost: the translucent tile the window will
    /// occupy, the insertion bar on a split seam, and the action label
    /// on the ghost itself. Append (no tile) ghosts the whole card.
    @ViewBuilder
    private func dropGhost(target: MapaDropTarget,
                           draggingWindow: (tile: MapaWindowTile, cardId: String, location: CGPoint)) -> some View {
        let appendsOnly = draggingWindow.tile.isFloating
            || (draggingWindow.tile.tabCount > 1 && target.zone == .tab)
        if let tileId = target.tileId, let zone = target.zone, !appendsOnly,
           let tileFrame = tileFrames[tileId]?.frame {
            let ghost = mapaDropGhostFrame(zone, in: tileFrame)
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .fill(mapaAccentColor.opacity(0.28))
                .overlay {
                    RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                        .strokeBorder(mapaAccentColor, lineWidth: 2)
                }
                .overlay {
                    if ghost.width > 64, ghost.height > 28 {
                        Text(target.label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(mapaAccentColor)
                            .lineLimit(1)
                    }
                }
                .frame(width: ghost.width, height: ghost.height)
                .position(x: ghost.midX, y: ghost.midY)
                .allowsHitTesting(false)
            if let bar = mapaDropInsertionBar(zone, in: tileFrame) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(mapaAccentColor)
                    .frame(width: bar.width, height: bar.height)
                    .position(x: bar.midX, y: bar.midY)
                    .allowsHitTesting(false)
            }
        } else if let cardFrame = cardFrames[target.cardId] {
            let ghost = cardFrame.insetBy(dx: 4, dy: 4)
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .fill(mapaAccentColor.opacity(0.14))
                .overlay {
                    RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                        .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .foregroundStyle(mapaAccentColor)
                }
                .overlay(alignment: .bottom) {
                    Text("Move here")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(mapaAccentColor)
                        .padding(.bottom, SpacingToken.s)
                }
                .frame(width: ghost.width, height: ghost.height)
                .position(x: ghost.midX, y: ghost.midY)
                .allowsHitTesting(false)
        }
    }

    private func dragChip(title: String, subtitle: String?, location: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            if let subtitle {
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, SpacingToken.s)
        .padding(.vertical, 6)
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
    private func cardView(_ card: MapaWorkspaceCard, selected: Bool, width: CGFloat) -> some View {
        let isDropCard = draggingWindow != nil && dropTarget?.cardId == card.id
        let isReorderTarget = reorderTarget?.targetId == card.id
        let isSwapTarget = cardSwapTarget?.id == card.id
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            cardHeader(card)
                .frame(height: 24)
            schematic(card, selected: selected)
                .frame(height: mapaCardSchematicHeight)
        }
        .padding(10)
        .frame(width: width, height: mapaCardHeight)
        .background {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .fill(Color.primary.opacity(selected ? GlassToken.fillActive : GlassToken.fillResting))
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.section, style: .continuous)
                .strokeBorder(isDropCard || isReorderTarget || isSwapTarget ? mapaAccentColor
                              : selected ? mapaAccentColor : Color.primary.opacity(GlassToken.cardStroke),
                              lineWidth: isDropCard || isReorderTarget || isSwapTarget || selected ? 2 : StrokeToken.hairline)
        }
        .overlay(alignment: reorderTarget?.placeAfter == true ? .trailing : .leading) {
            if isReorderTarget {
                RoundedRectangle(cornerRadius: 2)
                    .fill(mapaAccentColor)
                    .frame(width: 4)
                    .padding(.vertical, SpacingToken.s)
            }
        }
        .overlay(alignment: .topTrailing) {
            if isSwapTarget {
                Label("Swap displays", systemImage: "arrow.left.arrow.right")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, SpacingToken.s)
                    .padding(.vertical, SpacingToken.xxs)
                    .background(Capsule().fill(mapaAccentColor.opacity(0.2)))
                    .padding(SpacingToken.s)
                    .allowsHitTesting(false)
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
        .accessibilityLabel("\(workspaceTitle(card.displayName)), \(pluralizedCount(card.tiles.count, "window"))\(card.isFocused ? ", current" : "")")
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
            if model.monitors.count > 1 {
                Menu {
                    ForEach(model.monitors) { monitor in
                        Button {
                            actions.assignMonitor(card.id, monitor.key)
                        } label: {
                            Label(monitor.name,
                                  systemImage: monitor.key == card.monitorKey ? "checkmark" : "display")
                        }
                        .disabled(monitor.key == card.monitorKey)
                    }
                } label: {
                    Image(systemName: "display").font(.caption)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .foregroundStyle(.secondary)
                .help("Show this workspace on a display (⌘⌥arrows, or drag the card onto a display name)")
                .accessibilityLabel("Show \(card.displayName) on a display, currently \(card.monitorName)")
            }
            Text(pluralizedCount(card.tiles.reduce(0) { $0 + $1.allMemberIds.count }, "window"))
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
                    // Onto another display's header: show it there.
                    // Anywhere else on cards: reorder, as before.
                    if let monitor = model.monitors.first(where: { monitor in
                        monitor.key != card.monitorKey
                            && monitorFrames[monitor.key]?.contains(value.location) == true
                    }) {
                        actions.assignMonitor(card.id, monitor.key)
                        return
                    }
                    // Onto a card on another display: swap displays.
                    if let swapTargetId = mapaCardSwapTarget(at: value.location,
                                                             cardFrames: orderedCardFrames,
                                                             cards: model.cards,
                                                             draggingId: card.id) {
                        actions.swapMonitor(card.id, swapTargetId)
                        return
                    }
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
            // Resolved, never raw: stale/overlapping saved frames fall
            // back to a grid instead of drawing titles over each other.
            let resolved = mapaResolvedUnitFrames(card.tiles)
            ZStack {
                RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                    .fill(Color.primary.opacity(GlassToken.fillFaint))
                if card.tiles.isEmpty {
                    Text("Empty").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(card.tiles.enumerated()), id: \.element.id) { index, tile in
                    let unit = resolved[index]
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
        let isEnterTarget = cardSelected
            && model.enterTile.map { tile.allMemberIds.contains($0.id) } == true
        // Text budget from the rectangle itself: long titles truncate
        // in the middle to a character cap, small tiles go icon-only,
        // and the content is clipped to the rectangle — nothing spills
        // over neighbours. Full title: tooltip, selection bar, VoiceOver.
        // A tabbed tile draws its tabs, not just a count: a mini strip
        // across the top (each tab's icon and title, the shown tab
        // highlighted) over stacked-card layers, degrading to icon
        // segments and then to the count badge as the rectangle shrinks.
        // The stack inset is reserved before measuring the strip.
        let stripLayout = mapaTabStripLayout(
            frameSize: CGSize(width: frame.width - 8, height: frame.height - 8),
            tabCount: tile.tabCount)
        let stacked = stripLayout.mode != .hidden
        let activeMember = tile.tabMembers.first(where: \.isActive)
        let baseLayout = mapaTileTextLayout(
            frameSize: frame.size,
            hasBadges: tile.isFloating || tile.isMinimized
                || (tile.tabCount > 1 && stripLayout.mode != .titled))
        // The strip takes the top ~22pt, so the body title yields a line
        // on shorter tiles instead of crowding the segments.
        let layout = stacked
            ? MapaTileTextLayout(iconSize: baseLayout.iconSize,
                                 titleLines: min(baseLayout.titleLines, frame.height >= 124 ? 2 : 1),
                                 showsBadges: baseLayout.showsBadges,
                                 maxTitleCharacters: baseLayout.maxTitleCharacters)
            : baseLayout
        return VStack(spacing: SpacingToken.xxs) {
            if stacked {
                MapaTileTabStripView(tile: tile, layout: stripLayout)
            }
            if let icon = activeMember?.icon ?? tile.icon {
                Image(nsImage: icon).resizable()
                    .frame(width: layout.iconSize, height: layout.iconSize)
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: layout.iconSize * 0.8))
                    .accessibilityHidden(true)
            }
            if let displayedTitle = mapaTruncatedTileTitle(activeMember?.title ?? tile.title, layout: layout) {
                Text(displayedTitle)
                    .font(.system(size: TypographyToken.footnote))
                    .lineLimit(layout.titleLines)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
                    .frame(maxWidth: max(0, frame.width - 8),
                           minHeight: CGFloat(layout.titleLines) * 14,
                           alignment: .top)
            }
            if layout.showsBadges {
                HStack(spacing: SpacingToken.xs) {
                    if tile.isFloating { MapaTileBadgeView(text: "floating") }
                    if tile.isMinimized { MapaTileBadgeView(text: "minimized") }
                    // Secondary once the strip shows the tabs themselves.
                    if tile.tabCount > 1, stripLayout.mode != .titled {
                        MapaTileBadgeView(text: pluralizedCount(tile.tabCount, "tab"))
                    }
                }
                .lineLimit(1)
            }
        }
        .padding(SpacingToken.xs)
        // Room for the stacked layers peeking out at the top and right.
        .padding(.top, stacked ? 8 : 0)
        .padding(.trailing, stacked ? 8 : 0)
        .frame(width: frame.width, height: frame.height)
        .clipped()
        .background {
            MapaTileBackgroundView(stacked: stacked, isFocused: tile.isFocused,
                                   isFloating: tile.isFloating)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RadiusToken.row, style: .continuous)
                .strokeBorder(isEnterTarget || tile.isFocused ? mapaAccentColor : Color.primary.opacity(GlassToken.borderOpacity),
                              lineWidth: isEnterTarget ? 2 : StrokeToken.hairline)
                .padding(.top, stacked ? 8 : 0)
                .padding(.trailing, stacked ? 8 : 0)
        }
        .opacity(tile.isMinimized ? 0.55 : draggingWindow?.tile.id == tile.id ? 0.35 : 1)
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
                    if let target = dropTarget, let tileId = target.tileId, let zone = target.zone {
                        previousDropZone = (tileId, zone)
                    } else {
                        previousDropZone = nil
                    }
                    model.select(cardId: card.id)
                    model.selectedTileId = tile.id
                }
                .onEnded { value in
                    defer { draggingWindow = nil; previousDropZone = nil }
                    // Drop what the ghost showed (hysteresis included),
                    // not a raw re-resolve at the release point.
                    let shownTarget = dropTarget
                    let shownDestination = dropDestination
                    guard !tile.isMinimized,
                          let destination = shownTarget.map(MapaWindowDropDestination.workspace) ?? shownDestination
                    else { return }
                    switch destination {
                        case .newWorkspace:
                            actions.moveWindowToNewWorkspace(tile.id, tile.tabCount, ghostMonitorKey)
                        case .workspace(let target):
                            guard target.cardId != card.id || (target.tileId != nil && target.tileId != tile.id)
                            else { return }
                            actions.moveWindow(tile.id, tile.tabCount, target)
                    }
                })
        .help(mapaTileAccessibilityLabel(tile) + (tile.isMinimized ? " (minimized)" : "")
            + "\nDrag to another workspace, or onto + for a new one \u{00b7} Tab selects, \u{2325}arrows move")
        .accessibilityLabel(mapaTileAccessibilityLabel(tile))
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
