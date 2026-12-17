import AppKit
import Common
import SwiftUI

/// Accent for Mapa selection/current markers: the shared chrome accent
/// (`accent-color` config, else the system accent) — the same color the
/// borders, tab pills and hover bar draw with.
@MainActor
var mapaAccentColor: Color { Color(nsColor: winMuxAccentColor) }

/// Reorganize callbacks the panel wires to live-tree mutations.
struct MapaActions {
    var moveWindow: @MainActor (UInt32, Int, MapaDropTarget) -> Void = { _, _, _ in }
    /// Window id, tab count, and the ghost's display key: the new
    /// workspace is created on the ghost's display.
    var moveWindowToNewWorkspace: @MainActor (UInt32, Int, String?) -> Void = { _, _, _ in }
    var reorder: @MainActor (String, String?) -> Void = { _, _ in }
    var assignMonitor: @MainActor (String, String) -> Void = { _, _ in }
    var swapMonitor: @MainActor (String, String) -> Void = { _, _ in }
    /// Create a new empty workspace; the entry point picks the display
    /// (ghost/header button: main, Cmd+N: selected card's display).
    var create: @MainActor (MapaCreateEntry) -> Void = { _ in }
    var close: @MainActor (String) -> Void = { _ in }
    var undo: @MainActor () -> Void = {}
    /// Explicit undo of native fullscreen from its exceptional card:
    /// exit the Space, window returns as a tile in its origin workspace.
    var exitNativeFullscreen: @MainActor (UInt32) -> Void = { _ in }
}

struct MapaCardFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct MapaTileFrame: Equatable {
    let cardId: String
    let frame: CGRect
}

struct MapaTileFramesKey: PreferenceKey {
    static let defaultValue: [UInt32: MapaTileFrame] = [:]
    static func reduce(value: inout [UInt32: MapaTileFrame], nextValue: () -> [UInt32: MapaTileFrame]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// Frame of the dashed "+" ghost card, a drop target while dragging a
/// window: dropping there creates a new workspace holding it.
/// Frames of the display-group headers: dropping a dragged card on
/// another display's header shows that workspace there.
struct MapaMonitorFramesKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct MapaNewWorkspaceFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil
    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = nextValue() ?? value
    }
}

