import Foundation
import Common

struct MenuBarConfig: ConvenienceCopyable, Equatable, Sendable {
    var indicator: MenuBarIndicator = .icon
    var iconAppearance: MenuBarIconAppearance = .color
    /// Tray workspace list: occupied + current + first empty (Spaceman
    /// style), or every user-facing workspace.
    var workspaceList: MenuBarWorkspaceList = .occupiedFirstEmpty
    /// Keybinding hints in the tray menu: compact (one key equivalent),
    /// full (bracketed notation list), or off.
    var hints: MenuBarHints = .compact
}

enum MenuBarWorkspaceList: String, CaseIterable, Identifiable, Sendable {
    case occupiedFirstEmpty = "occupied-first-empty"
    case all
    var id: String { rawValue }
    var title: String {
        switch self {
            case .occupiedFirstEmpty: "Occupied + first empty"
            case .all: "All workspaces"
        }
    }
}

enum MenuBarHints: String, CaseIterable, Identifiable, Sendable {
    case compact, full, off
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// Tray list filter, pure for tests: keep occupied and current
/// workspaces plus the first empty one, in presentation order.
func trayWorkspaceFilter<T>(_ items: [T], mode: MenuBarWorkspaceList,
                            isOccupied: (T) -> Bool, isCurrent: (T) -> Bool) -> [T] {
    guard mode == .occupiedFirstEmpty else { return items }
    var keptEmpty = false
    return items.filter { item in
        if isOccupied(item) || isCurrent(item) { return true }
        if keptEmpty { return false }
        keptEmpty = true
        return true
    }
}

enum MenuBarIconAppearance: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case color
    case monochrome

    var id: String { rawValue }

    var title: String {
        switch self {
            case .color: "Color"
            case .monochrome: "Monochrome"
        }
    }
}

enum MenuBarIndicator: String, CaseIterable, Identifiable, Sendable {
    case icon, workspace
    /// The workspace of every display, the main one first, with the focused display's in bold.
    case allDisplays = "all-displays"
    var id: String { rawValue }
}

/// One display's entry in the menu bar when it lists every display.
struct MenuBarDisplayIndicator: Equatable {
    let text: String
    let isFocused: Bool
}

func menuBarWorkspaceIndicator(label: String?, number: Int) -> String {
    let label = label?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return label.first.map { String($0).uppercased() } ?? String(number)
}

/// The main display first, then the others in their given order, so the main display's
/// number never moves in the menu bar.
func mainDisplayFirst<T>(_ displays: [T], isMain: (T) -> Bool) -> [T] {
    displays.filter(isMain) + displays.filter { !isMain($0) }
}
