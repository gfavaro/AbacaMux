import AppKit
import Common
import SwiftUI

private let mapaPanelId = "AbacaMux.mapa"

/// Fullscreen schematic overview of every workspace, grouped by monitor.
/// Opens with the old palette shortcut (the palette fused into it):
/// typing filters by workspace/app/title, arrows move over cards, Enter
/// enters the space (or focuses the searched/Tab-selected window), Esc
/// closes and restores focus. F2 or the pencil renames inline. App
/// switches (Cmd-Tab and friends) close it without restoring focus, so
/// it never fights the system switcher.
@MainActor
final class MapaPanel: NSPanelHud {
    static let shared = MapaPanel()
    private let hostingView = NSHostingView(rootView: AnyView(EmptyView()))
    let model = MapaModel()
    private(set) var isMapaActive = false
    private var previousFocusedWindowId: UInt32?
    private let loadCards: @MainActor () async -> [MapaWorkspaceCard]
    var undoStack = MapaUndoStack<MapaUndoEntry>()
    private var reloadGeneration = 0

    /// One delayed reload after a mutation/open: the light session's
    /// scheduled post-refresh (and background title refresh) can land
    /// after the immediate reload, and the cards must reflect the new
    /// layout without reopening the Mapa. A newer mutation supersedes
    /// a pending settled reload via the generation counter.
    func scheduleSettledReload() {
        reloadGeneration += 1
        let generation = reloadGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, isMapaActive, reloadGeneration == generation else { return }
            await reloadCards(selecting: model.selectedCard?.id)
        }
    }
    private var activationObserverTokens: [NSObjectProtocol] = []
    /// Injectable for tests; Cmd+, opens Settings, macOS-style.
    var openSettings: @MainActor () -> Void = { ShortcutSettingsModel.shared.requestWindowOpen() }

    func loadCardsForReload() async -> [MapaWorkspaceCard] { await loadCards() }

    isolated deinit {
        activationObserverTokens.forEach { token in
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            NotificationCenter.default.removeObserver(token)
        }
    }
    private let nativePresentation: Bool

    init(loadCards: (@MainActor () async -> [MapaWorkspaceCard])? = nil,
         nativePresentation: Bool = true) {
        self.loadCards = loadCards ?? { await buildMapaCards() }
        self.nativePresentation = nativePresentation
        super.init()
        identifier = NSUserInterfaceItemIdentifier(mapaPanelId)
        hasShadow = false
        isFloatingPanel = true
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        backgroundColor = .clear
        applyWinMuxLayer(.overlay)
        // ignoresCycle keeps the panel out of Cmd-` window cycling; the
        // activation observers below close it on app switches. Without
        // them the fullscreen, status-bar-level panel (hidesOnDeactivate
        // is false for HUD panels) stayed on top of the app Cmd-Tab had
        // just switched to, which felt like the switcher was broken.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        installActivationObservers()
        contentView = hostingView
        hostingView.frame = contentView?.bounds ?? .zero
        hostingView.autoresizingMask = [.width, .height]
    }

    /// Close when the user leaves for another app or Space. Focus is
    /// deliberately not restored: the switcher/activation already chose
    /// the next focus, and restoring the pre-Mapa window would fight it.
    /// Esc keeps its restore-focus semantics; this path is only for
    /// external activation changes.
    private func installActivationObservers() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        activationObserverTokens.append(workspaceCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main,
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            Task { @MainActor in self?.handleExternalActivation(pid: pid) }
        })
        activationObserverTokens.append(workspaceCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            Task { @MainActor in self?.dismissForExternalActivation() }
        })
        activationObserverTokens.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main,
        ) { [weak self] _ in
            Task { @MainActor in self?.dismissForExternalActivation() }
        })
    }

    /// Another app became active (Cmd-Tab, Dock click, Mission Control
    /// pick): close. Our own activation — `show()` activates AbacaMux so
    /// the search field can take keys — must not close the Mapa it just
    /// opened.
    func handleExternalActivation(pid: pid_t?) {
        guard let pid, pid != NSRunningApplication.current.processIdentifier else { return }
        dismissForExternalActivation()
    }

    func dismissForExternalActivation() {
        guard isMapaActive else { return }
        dismiss(restoreFocus: false)
    }

    func toggle() async {
        if isMapaActive { dismiss(restoreFocus: true) } else { await show() }
    }

    /// Opens the Mapa. Keyboard/menu opens land on the focused
    /// display; the swipe gesture passes the display under the cursor
    /// (`onMonitorKey`, a `mapaMonitorKey`), because a gesture acts
    /// where the hand is, not where focus happens to be — the same
    /// rule workspace swipes already follow. An unknown key (display
    /// unplugged mid-gesture) falls back to the focused display.
    func show(onMonitorKey preferredMonitorKey: String? = nil) async {
        guard !isMapaActive else { return }
        let showStarted = CACurrentMediaTime()
        defer {
            if isMapaActive {
                WorkspaceMotionDiagnostics.record("Mapa open to presented",
                                                  milliseconds: (CACurrentMediaTime() - showStarted) * 1000)
            }
        }
        isMapaActive = true
        runtime.publicState.paletteVisible = true
        requestPublicStateUpdate()
        previousFocusedWindowId = focus.windowOrNil?.windowId
        let cards = await loadCards()
        guard isMapaActive else { return }
        model.cards = cards
        model.monitors = buildMapaMonitors()
        model.query = ""
        model.selectedTileId = nil
        model.renamingCardId = nil
        model.confirmCloseCardId = nil
        model.statusMessage = nil
        model.undoDescription = nil
        undoStack.clear()
        model.selection = mapaInitialSelection(cards: cards, preferredMonitorKey: preferredMonitorKey)
        guard nativePresentation else { return }
        // Fullscreen on the chosen monitor, schematic only. The
        // background covers the notch/menu-bar strip; content insets
        // below the visible frame so nothing hides under the notch.
        let monitor = preferredMonitorKey.flatMap { key in
            sortedMonitors.first { mapaMonitorKey($0) == key }
        } ?? focus.workspace.workspaceMonitor
        // Reserve the menu-bar height even when it auto-hides (visible
        // frame then starts at the top): the reveal strip must not land
        // on the search field. 28pt fallback, as the retired sidebar
        // reserved, when the system reports no height.
        let menuBarHeight = NSApp.mainMenu?.menuBarHeight ?? 0
        model.topContentInset = mapaTopContentInset(
            monitorTop: monitor.rect.topLeftY,
            visibleTop: monitor.visibleRect.topLeftY,
            menuBarHeight: menuBarHeight > 0 ? menuBarHeight : 28)
        let monitorRect = monitor.rect
        setFrame(
            NSRect(x: monitorRect.topLeftX,
                   y: (NSScreen.screens.first?.frame.maxY ?? 0) - monitorRect.topLeftY - monitorRect.height,
                   width: monitorRect.width, height: monitorRect.height),
            display: true, animate: false,
        )
        hostingView.rootView = AnyView(MapaView(
            model: model,
            onActivate: { [weak self] in self?.activateSelection() },
            onDismiss: { [weak self] in self?.dismiss(restoreFocus: true) },
            onRename: { [weak self] workspaceName, displayName in
                self?.renameMapaWorkspace(cardId: workspaceName, displayName: displayName)
            },
            actions: MapaActions(
                moveWindow: { [weak self] windowId, tabCount, target in
                    self?.moveMapaWindow(windowId: windowId, tabCount: tabCount, to: target)
                },
                moveWindowToNewWorkspace: { [weak self] windowId, tabCount, monitorKey in
                    self?.moveMapaWindowToNewWorkspace(windowId: windowId, tabCount: tabCount,
                                                       monitorKey: monitorKey)
                },
                reorder: { [weak self] cardId, before in
                    self?.reorderMapaWorkspace(cardId: cardId, before: before)
                },
                assignMonitor: { [weak self] cardId, monitorKey in
                    self?.assignMapaWorkspace(cardId: cardId, monitorKey: monitorKey)
                },
                swapMonitor: { [weak self] cardId, targetCardId in
                    self?.swapMapaWorkspace(cardId: cardId, with: targetCardId)
                },
                create: { [weak self] entry in self?.createMapaWorkspace(entry: entry) },
                close: { [weak self] cardId in self?.closeMapaWorkspace(cardId: cardId) },
                undo: { [weak self] in self?.undoLastMapaAction() },
                exitNativeFullscreen: { [weak self] windowId in self?.exitNativeFullscreen(windowId) },
            ),
        ))
        // Glide in on WindowMotion's spring (see mapaGlideBaseline):
        // rises and settles like the windows it reorganizes. Dismissal
        // stays instant so Esc never waits on animation.
        let glide = mapaGlideBaseline(durationMs: config.animations.durationMs,
                                      animationsEnabled: config.animations.enabled,
                                      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        model.openingProgress = glide > 0 ? 0 : 1
        orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        makeKey()
        if glide > 0 {
            let rate = windowMotionSpringRate(baselineDuration: glide)
            DispatchQueue.main.async { [weak self] in
                guard let self, isMapaActive else { return }
                withAnimation(.interpolatingSpring(mass: 1, stiffness: rate * rate, damping: 2 * rate)) {
                    model.openingProgress = 1
                }
            }
        }
        if let field = hostingView.firstDescendant(ofType: NativeSearchField.self) {
            makeFirstResponder(field)
        }
        scheduleSettledReload()
    }

    func dismiss(restoreFocus: Bool) {
        guard isMapaActive else { return }
        isMapaActive = false
        runtime.publicState.paletteVisible = false
        requestPublicStateUpdate()
        orderOut(nil)
        hostingView.rootView = AnyView(EmptyView())
        model.query = ""
        model.renamingCardId = nil
        model.confirmCloseCardId = nil
        undoStack.clear()
        model.undoDescription = nil
        if restoreFocus, let windowId = previousFocusedWindowId,
           let window = Window.get(byId: windowId) {
            window.nativeFocus()
        }
        previousFocusedWindowId = nil
    }

    /// Enter / double-click: focus the searched/Tab-selected window
    /// when there is one, else a native-fullscreen window's Space
    /// when the card holds one, otherwise switch to the workspace.
    /// Focusing a fullscreen window raises it through the public AX
    /// path (see MacWindow.nativeFocus), which is what asks macOS to
    /// switch to its Space; no private Spaces API.
    func activateSelection() {
        guard let card = model.selectedCard else { return }
        let target = mapaActivateTarget(card: card, enterTile: model.enterTile)
        dismiss(restoreFocus: false)
        switch target {
            case .window(let windowId):
                selectWindow(windowId)
            case .workspace(let cardId):
                runMapaSession {
                    guard let workspace = Workspace.existing(byName: cardId) else { return }
                    _ = activateWorkspaceForUser(workspace, on: focus.workspace.workspaceMonitor)
                }
        }
    }

    /// Explicit "Exit fullscreen" on the exceptional card (or
    /// Ctrl+Cmd+F with it selected): leave the native Space; the
    /// window returns as a tile in its origin workspace and the
    /// exceptional card disappears on reload. No intercept/retry:
    /// this only runs when the user asks to undo fullscreen.
    func exitNativeFullscreen(_ windowId: UInt32) {
        // AXFullScreen=false is silently refused from another Space:
        // go to the window first (closing the Mapa), then exit, and
        // land on the window as a tile in its origin workspace.
        dismiss(restoreFocus: false)
        runMapaSession {
            guard let window = Window.get(byId: windowId) as? MacWindow else { return }
            bringWindowForward(windowId)
            try? await Task.sleep(for: .milliseconds(1200))
            _ = try? await window.pressFullscreenButton()
            window.invalidateLastKnownNativeState()
            try? await Task.sleep(for: .milliseconds(1200))
            if window.needsNativeFullscreenRaise {
                window.setNativeFullscreen(false)
                window.invalidateLastKnownNativeState()
                try? await Task.sleep(for: .milliseconds(1200))
            }
            scheduleRefreshSession(.globalObserver("mapaExitNativeFullscreen"))
            try? await Task.sleep(for: .milliseconds(500))
            bringWindowForward(windowId)
        }
    }

    private func selectWindow(_ windowId: UInt32) {
        Task { @MainActor in
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            await runUnattendedLightSession(.menuBarButton, token, shouldSchedulePostRefresh: true) {
                guard let window = Window.get(byId: windowId) else {
                    MessageModel.shared.message = Message(description: "Window no longer available",
                                                          body: "It closed before the Mapa selection ran.")
                    return
                }
                if window.parent is MacosMinimizedWindowsContainer, let nativeWindow = window as? MacWindow {
                    do {
                        guard try await restoreMinimizedWindow(nativeWindow) else {
                            MessageModel.shared.message = Message(description: "Could not restore minimized window",
                                                                  body: "The app did not confirm that the window was restored.")
                            return
                        }
                    } catch is CancellationError {
                        return
                    } catch {
                        MessageModel.shared.message = Message(description: "Could not restore minimized window",
                                                              body: "The app did not confirm that the window was restored.")
                        return
                    }
                }
                if let window = window as? MacWindow, runtime.scratchpad.contains(window) {
                    let workspace = runtime.scratchpad.presentedWorkspace(for: window) ?? focus.workspace
                    if try await !runtime.scratchpad.reveal(window, on: workspace) {
                        MessageModel.shared.message = Message(description: "Could not show scratchpad window",
                                                              body: "Try again from the Scratchpad menu.")
                    }
                } else {
                    bringWindowForward(windowId)
                }
            }
        }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, isMapaActive, model.renamingCardId == nil,
           !overlayHasMarkedText(firstResponder) {
            // Rename: the configured shortcut (Cmd+R by default) and F2
            // always; typing keeps filtering.
            if let card = model.selectedCard,
               event.keyCode == 120 || mapaShortcutMatches(config.mapa.parsedRenameShortcut, event: event) {
                beginRename(card)
                return
            }
            // Mac conventions first: Cmd+, opens Settings (closing the
            // Mapa; plain comma still types into the filter), Cmd+W
            // closes the Mapa like a window, restoring focus like Esc.
            if mapaSettingsKey(keyCode: event.keyCode, modifierFlags: event.modifierFlags,
                               character: event.charactersIgnoringModifiers) {
                dismiss(restoreFocus: false)
                openSettings()
                return
            }
            if mapaCloseKey(keyCode: event.keyCode, modifierFlags: event.modifierFlags,
                            character: event.charactersIgnoringModifiers) {
                dismiss(restoreFocus: true)
                return
            }
            // System exits (Cmd-Tab, Cmd-H, Mission Control keys) close
            // the Mapa and fall through to super, so macOS still runs
            // the switch/hide. Most never reach the app — WindowServer
            // takes them first — which is why the activation observers
            // above are the primary path; this covers the ones that do
            // arrive, and keeps the search field from swallowing them
            // as Tab cycling or text.
            if mapaSystemExitKey(keyCode: event.keyCode, modifierFlags: event.modifierFlags,
                                 character: event.charactersIgnoringModifiers) {
                dismiss(restoreFocus: false)
            }
            if isMapaActive, event.keyCode == 3,
               event.modifierFlags.intersection([.command, .option, .control, .shift]) == [.command, .control],
               let card = model.selectedCard,
               let tile = model.enterTile?.isNativeFullscreen == true ? model.enterTile : card.nativeFullscreenTile {
                model.selectedTileId = tile.id
                exitNativeFullscreen(tile.id)
                return
            }
            if isMapaActive, handleReorganizeKey(event) { return }
        }
        super.sendEvent(event)
    }

    /// Reorganize keyboard equivalents: Cmd+Z undo, Cmd+N new space,
    /// Cmd+Option+arrows show the selected space on the display that way,
    /// Cmd+Backspace close, Shift+arrows reorder the selected space,
    /// Option+arrows move the Tab-selected window to the adjacent card —
    /// Option+Right past the last card or Option+Down from the last row
    /// creates a new workspace holding it, like dropping it on "+".
    /// (Not while filtering: the ghost card is hidden then, and "last"
    /// would only mean last match.)
    private func handleReorganizeKey(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == [.command], key == "z" {
            undoLastMapaAction()
            return true
        }
        if flags == [.command], key == "n" {
            createMapaWorkspace(entry: .keyboard)
            return true
        }
        if flags == [.command], event.keyCode == 51 || event.keyCode == 117 {
            if let card = model.selectedCard { closeMapaWorkspace(cardId: card.id) }
            return true
        }
        let arrows: [UInt16: (dx: Int, dy: Int)] = [123: (-1, 0), 124: (1, 0), 126: (0, -1), 125: (0, 1)]
        guard let arrow = arrows[event.keyCode], let card = model.selectedCard else { return false }
        if flags == [.command, .option] {
            // Explicit display choice for the selected workspace. No
            // wrap and no auto-move: edge/single-display are status
            // lines, not silent relocations.
            guard model.monitors.count > 1 else {
                model.statusMessage = "Only one display is connected; \(card.displayName) stays here."
                return true
            }
            guard let target = mapaMonitorInDirection(from: card.monitorKey,
                                                      dx: arrow.dx, dy: arrow.dy,
                                                      monitors: model.monitors) else {
                model.statusMessage = "No display in that direction."
                return true
            }
            assignMapaWorkspace(cardId: card.id, monitorKey: target.key)
            return true
        }
        if flags == [.shift] {
            reorderMapaWorkspace(cardId: card.id, by: arrow.dx + arrow.dy)
            return true
        }
        if flags == [.option] {
            guard let tile = model.enterTile ?? card.tiles.first(where: { $0.id == model.selectedTileId }) else {
                model.statusMessage = "Tab selects a window first; Option+arrows then move it to the adjacent workspace."
                return true
            }
            guard model.selectedTileId != nil else {
                model.statusMessage = "Tab selects a window first; Option+arrows then move it to the adjacent workspace."
                return true
            }
            let filtered = model.filteredCards
            if model.query.isEmpty,
               mapaOptionArrowCreatesWorkspace(current: model.selection, dx: arrow.dx, dy: arrow.dy,
                                               count: filtered.count, columns: model.selectedCardColumns) {
                moveMapaWindowToNewWorkspace(windowId: tile.id, tabCount: tile.tabCount)
                return true
            }
            let targetIndex = mapaGridSelection(current: model.selection, dx: arrow.dx, dy: arrow.dy,
                                                count: filtered.count, columns: model.selectedCardColumns)
            guard targetIndex != model.selection, filtered.indices.contains(targetIndex) else { return true }
            moveMapaWindow(windowId: tile.id, tabCount: tile.tabCount,
                           to: MapaDropTarget(cardId: filtered[targetIndex].id, tileId: nil, zone: nil))
            return true
        }
        return false
    }

    func beginRename(_ card: MapaWorkspaceCard) {
        model.select(cardId: card.id)
        model.renameText = card.displayName
        model.renamingCardId = card.id
    }

    override func keyDown(with event: NSEvent) {
        guard isMapaActive, !overlayHasMarkedText(firstResponder),
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
            super.keyDown(with: event); return
        }
        switch event.keyCode {
        case 53:
            if model.renamingCardId != nil {
                model.renamingCardId = nil
            } else if model.confirmCloseCardId != nil {
                model.confirmCloseCardId = nil
                model.statusMessage = nil
            } else {
                dismiss(restoreFocus: true)
            }
        case 36, 76:
            if model.renamingCardId != nil {
                super.keyDown(with: event)
            } else if let confirmId = model.confirmCloseCardId {
                closeMapaWorkspace(cardId: confirmId)
            } else {
                activateSelection()
            }
        default: super.keyDown(with: event)
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private extension NSView {
    func firstDescendant<T: NSView>(ofType type: T.Type) -> T? {
        for subview in subviews {
            if let match = subview as? T ?? subview.firstDescendant(ofType: type) { return match }
        }
        return nil
    }
}

/// Keys that hand control back to macOS: Cmd-Tab / Cmd-Shift-Tab (app
/// switcher), Cmd-` (window cycling), Cmd-H / Cmd-Option-H (hide),
/// Ctrl+arrows (Mission Control, App Exposé, Space switching) and F3
/// (Mission Control). The Mapa closes and lets the event through
/// instead of trapping it in the search field.
func mapaSystemExitKey(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags,
                       character: String?) -> Bool {
    let flags = modifierFlags.intersection([.command, .option, .control, .shift])
    switch keyCode {
        case 48: // Tab
            return flags == [.command] || flags == [.command, .shift]
        case 50: // `
            return flags == [.command] || flags == [.command, .shift]
        case 123, 124, 125, 126: // arrows
            return flags == [.control]
        case 99: // F3
            return flags.isEmpty
        default:
            return character?.lowercased() == "h" &&
                (flags == [.command] || flags == [.command, .option])
    }
}

/// Cmd+, — the macOS Settings convention. Command only: a plain comma
/// (or Shift+comma) still types into the Mapa filter.
func mapaSettingsKey(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags,
                     character: String?) -> Bool {
    modifierFlags.intersection([.command, .option, .control, .shift]) == [.command] &&
        (keyCode == 43 || character == ",")
}

/// Cmd+W — close the Mapa like a window. Command only, so typing and
/// Option/Control chords keep their Mapa meanings.
func mapaCloseKey(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags,
                  character: String?) -> Bool {
    modifierFlags.intersection([.command, .option, .control, .shift]) == [.command] &&
        (keyCode == 13 || character?.lowercased() == "w")
}

/// Whether a key event is the configured Mapa shortcut. F-keys match by
/// key code (they type no character); other keys by the character ignoring
/// modifiers, so Shift+R still reads as `r` with the shift modifier set.
func mapaShortcutMatches(_ shortcut: MapaShortcut, event: NSEvent) -> Bool {
    var modifiers = Set<MapaShortcut.Modifier>()
    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    if flags.contains(.command) { modifiers.insert(.cmd) }
    if flags.contains(.control) { modifiers.insert(.ctrl) }
    if flags.contains(.option) { modifiers.insert(.alt) }
    if flags.contains(.shift) { modifiers.insert(.shift) }
    guard modifiers == shortcut.modifiers else { return false }
    if shortcut.key.hasPrefix("f"), let number = Int(shortcut.key.dropFirst()) {
        // F1...F12 key codes are not contiguous; map the common ones.
        let keyCodes: [Int: UInt16] = [1: 122, 2: 120, 3: 99, 4: 118, 5: 96, 6: 97,
                                       7: 98, 8: 100, 9: 101, 10: 109, 11: 103, 12: 111]
        return keyCodes[number] == event.keyCode
    }
    return event.charactersIgnoringModifiers?.lowercased() == shortcut.key
}

/// Run a Mapa action inside a light session, surfacing failures as a notice.
@MainActor
func runMapaSession(_ body: @escaping @MainActor () async throws -> Void) {
    guard let token: RunSessionGuard = .isServerEnabled else { return }
    Task { @MainActor in
        do {
            try await runLightSession(.menuBarButton, token) {
                try await body()
            }
        } catch {
            MessageModel.shared.message = Message(
                description: "Mapa Error",
                body: error.localizedDescription,
            )
        }
    }
}


/// Which card is selected when the Mapa opens. A gesture open selects
/// the visible workspace of the display under the cursor, so Enter
/// lands where the hand already is; otherwise the focused workspace.
/// Falls back to the focused card, then the first card.
func mapaInitialSelection(cards: [MapaWorkspaceCard], preferredMonitorKey: String?) -> Int {
    if let preferredMonitorKey,
       let visible = cards.firstIndex(where: { $0.monitorKey == preferredMonitorKey && $0.isVisible }) {
        return visible
    }
    return cards.firstIndex(where: \.isFocused) ?? 0
}
