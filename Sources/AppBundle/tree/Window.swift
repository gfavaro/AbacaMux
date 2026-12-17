import AppKit
import Common

/// Abstract by convention (Swift classes cannot be abstract): action/geometry
/// methods `die` with the method named until a subclass (`MacWindow`, test
/// windows) overrides them; state queries default to `false`. Reaching a base
/// stub is a programming error and crashes with the diagnostic dump on purpose —
/// continuing with a guessed frame/title would corrupt the tree silently.
open class Window: TreeNode, Hashable {
    var directionalFocusOrder: UInt64 = 0
    let windowId: UInt32
    let app: any AbstractApp
    var restartIdentity: RestartWindowIdentity?
    /// Last trustworthy pre-parking frame in desktop unit coordinates; survives restart.
    var workspacePreviewFrame: CGRect?
    var preserveRestoredWorkspacePreview = false
    var lastFloatingSize: CGSize?
    // Width chosen by the user for a lone tile on ultrawide, persisted with its layout.
    var singleWindowManualWidth: CGFloat?
    var isFullscreen: Bool = false
    /// Scrolling concealment is independent of inactive-workspace corner parking.
    @MainActor private var scrollingColumnConcealed = false
    /// In a column off the Scrolling viewport, which macOS holds against the display edge.
    @MainActor var isConcealedByScrolling: Bool {
        get { scrollingColumnConcealed && nodeWorkspace?.arrangement == .scrolling && parent is TilingContainer }
        set { scrollingColumnConcealed = newValue }
    }
    var noOuterGapsInFullscreen: Bool = false
    var layoutReason: LayoutReason = .standard
    /// The user explicitly moved this floating window to its workspace
    /// (move-node-to-workspace, sidebar drag). Follow-app-activation must
    /// not undo that assignment by bringing the window to whichever
    /// workspace its app is next activated from; activation switches to
    /// the window's workspace instead, as it does for tiled windows.
    /// Cleared when the user changes the window's layout explicitly.
    var workspaceAssignmentIsExplicit = false
    /// Sticky floating window: follows workspace switches on its display
    /// (rebound to the newly active workspace), set by a `sticky = true`
    /// window rule or `ctl sticky`. Runtime only; rules reapply it.
    @MainActor var isSticky = false
    /// Ignored by a window rule (`ignore = true` / `ctl ignore`): parked
    /// in the popup container, unmanaged, exempt from popup revalidation.
    @MainActor var isIgnoredByRule = false
    @MainActor var isRestoringMinimizedWindow = false
    @MainActor private var minimizedOriginWorkspaceId: WorkspaceId?

    @MainActor var minimizedOriginWorkspace: Workspace? {
        minimizedOriginWorkspaceId.flatMap { runtime.workspaces.workspaceById[$0] }.flatMap {
            $0.isArchived ? nil : $0
        }
    }
    /// Event-invalidated caches of the native window state (frame, fullscreen, minimized),
    /// read on hot paths instead of polling every window over AX. Entering/exiting native
    /// fullscreen always resizes the window (invalidated via moved/resized events); minimize
    /// state changes emit miniaturized/deminiaturized events. nil means "no observation since
    /// the last event" and readers must fetch live.
    ///
    /// Writes go through the record methods below: an async AX observation races the very
    /// events that invalidate these caches, and a stale value written back after the
    /// transition's events were consumed would look valid forever (nothing would invalidate
    /// it again). Observed values are therefore discarded unless the generation captured
    /// before the fetch is still current.
    @MainActor private(set) var lastKnownActualRect: Rect? = nil
    @MainActor private(set) var lastKnownNativeFullscreen: Bool? = nil
    @MainActor private(set) var lastKnownNativeMinimized: Bool? = nil
    @MainActor private var lastKnownNativeStateCounter = GenerationCounter()
    /// Classification from the last binding decision. Dialogs/modals are exempt
    /// from parking and tab-hiding (their apps block on them); see WindowPresentation.
    @MainActor var axClassification: AxUiElementWindowType = .window
    @MainActor var isDialogOrModal: Bool { axClassification == .dialog || axClassification == .modalDialog }
    @MainActor var isModalDialog: Bool { axClassification == .modalDialog }

    @MainActor
    func invalidateLastKnownNativeState() {
        lastKnownNativeStateCounter.advance()
        lastKnownActualRect = nil
        lastKnownNativeFullscreen = nil
        lastKnownNativeMinimized = nil
    }

    /// Capture before starting an async AX observation and pass to the matching record method.
    @MainActor
    func nativeStateObservationToken() -> Generation { lastKnownNativeStateCounter.current }

    @MainActor
    func recordObservedActualRect(_ rect: Rect?, token: Generation) {
        if lastKnownNativeStateCounter.current == token {
            lastKnownActualRect = rect
            runtime.events.record(.nativeFrameObserved, source: .nativeState, generation: token.raw, windowID: windowId, observedFrame: rect)
        } else {
            runtime.events.record(.staleObservation, source: .nativeState, generation: token.raw, windowID: windowId)
        }
    }

    @MainActor
    func recordObservedNativeState(fullscreen: Bool, minimized: Bool, token: Generation) {
        if lastKnownNativeStateCounter.current == token {
            lastKnownNativeFullscreen = fullscreen
            lastKnownNativeMinimized = minimized
        } else {
            runtime.events.record(.staleObservation, source: .nativeState, generation: token.raw, windowID: windowId)
        }
    }

    /// For writers that know the current frame because they just set or saved it themselves
    /// (interaction-opacity parking/restore, initial registration). Supersedes any in-flight
    /// observation so a slow fetch can't clobber the deliberately written value.
    @MainActor
    func recordAuthoritativeActualRect(_ rect: Rect?) {
        lastKnownNativeStateCounter.advance()
        lastKnownActualRect = rect
        runtime.events.record(.nativeFrameWritten, source: .model, generation: lastKnownNativeStateCounter.current.raw, windowID: windowId, intendedFrame: rect)
    }

    @MainActor
    func readNativeState() async throws -> (fullscreen: Bool, minimized: Bool)? {
        let fullscreen = try await isMacosFullscreen
        let minimized = try await (!fullscreen).andAsync { @MainActor @Sendable in try await self.isMacosMinimized }
        return (fullscreen, minimized)
    }

    @MainActor var minimumLayoutSize: CGSize { .zero }

    @MainActor
    init(id: UInt32, _ app: any AbstractApp, lastFloatingSize: CGSize?, parent: NonLeafTreeNodeObject, adaptiveWeight: CGFloat, index: Int) {
        self.windowId = id
        self.app = app
        self.lastFloatingSize = lastFloatingSize
        super.init(parent: parent, adaptiveWeight: adaptiveWeight, index: index)
    }

    @MainActor static func get(byId windowId: UInt32) -> Window? { // todo make non optional
        if let window = MacWindow.allWindowsMap[windowId] { return window }
        return isUnitTest
            ? Workspace.all.flatMap { $0.allLeafWindowsRecursive }.first(where: { $0.windowId == windowId })
            : nil
    }

    @MainActor
    func closeAxWindow() { die("Window.closeAxWindow: subclass must override") }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(windowId)
    }

    func getAxSize() async throws -> CGSize? { die("Window.getAxSize: subclass must override") }
    var title: String { get async throws { die("Window.title: subclass must override") } }
    // State queries default to false (MacWindow overrides with native AX state);
    // the action/geometry methods here must be overridden, and `die` names the method.
    var isMacosFullscreen: Bool { get async throws { false } }
    var isMacosMinimized: Bool { get async throws { false } } // todo replace with enum MacOsWindowNativeState { normal, fullscreen, invisible }
    var isHiddenInCorner: Bool { die("Window.isHiddenInCorner: subclass must override") }
    @MainActor
    func nativeFocus() { die("Window.nativeFocus: subclass must override") }

    /// Whether focusing this window must go through the AX raise
    /// path instead of activation alone. A native-fullscreen window
    /// lives in its own Space: activating its app can leave macOS on
    /// the current Space, while focusing + raising the window itself
    /// is the public request that switches to that Space. There is
    /// no public Spaces API, so this raise is the whole mechanism —
    /// when macOS does not honour it, the focus log says so.
    @MainActor var needsNativeFullscreenRaise: Bool {
        parent is MacosFullscreenWindowsContainer || lastKnownNativeFullscreen == true
    }
    func getAxRect() async throws -> Rect? { die("Window.getAxRect: subclass must override") }
    func getCenter() async throws -> CGPoint? { try await getAxRect()?.center }

    @MainActor
    func setAxFrame(_ topLeft: CGPoint?, _ size: CGSize?) { die("Window.setAxFrame: subclass must override") }
}

enum LayoutReason: Codable, Equatable, Sendable {
    case standard
    /// Reason for the cur temp layout is macOS native fullscreen, minimize, or hide
    case macos(prevParentKind: NonLeafTreeNodeKind, prevWorkspaceName: String?)
}

extension Window {
    var isFloating: Bool { parent is Workspace } // todo drop. It will be a source of bugs when sticky is introduced

    @discardableResult
    @MainActor
    func bindAsFloatingWindow(to workspace: Workspace) -> BindingData? {
        bind(to: workspace, adaptiveWeight: WEIGHT_AUTO, index: INDEX_BIND_LAST)
    }

    @MainActor
    func rememberMacOsLayoutOrigin(detachFromWorkspace: Bool = false) {
        guard let parent else { return }
        minimizedOriginWorkspaceId = nil
        layoutReason = .macos(
            prevParentKind: parent.kind,
            prevWorkspaceName: detachFromWorkspace ? nil : nodeWorkspace?.name,
        )
    }

    @MainActor
    func rememberNativeMinimizeOrigin() {
        rememberMacOsLayoutOrigin(detachFromWorkspace: true)
        minimizedOriginWorkspaceId = nodeWorkspace?.id
    }

    func asMacWindow() -> MacWindow { self as! MacWindow }
}
