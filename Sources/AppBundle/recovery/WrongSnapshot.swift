import Common
import Foundation

/// Title-free snapshot taken when the user marks the moment wrong
/// (`ctl wrong`). Geometry, ids and bundle ids only: window titles and
/// screen capture never enter it, so it is safe to keep in the local
/// diagnostics.log and to paste into a bug report.
struct WrongSnapshot: Equatable {
    struct WindowEntry: Equatable {
        var id: UInt32
        var appBundleId: String
        var workspace: String
        var floating: Bool
        var fullscreen: Bool
        var frame: String
    }
    struct WorkspaceEntry: Equatable {
        var name: String
        var visible: Bool
        var arrangement: String
        var windowCount: Int
        var floatingCount: Int
    }
    struct MonitorEntry: Equatable {
        var width: Int
        var height: Int
        var isMain: Bool
        var activeWorkspace: String
    }

    var git: String
    var mode: String
    var enabled: Bool
    var focusedWindowId: UInt32?
    var focusedWorkspace: String
    var note: String?
    var monitors: [MonitorEntry]
    var workspaces: [WorkspaceEntry]
    var windows: [WindowEntry]

    /// One line per fact; the log detail joins them with "; " so the
    /// journal stays one event per line.
    var lines: [String] {
        var result = [
            "git=\(git) mode=\(mode) enabled=\(enabled) focusWindow=\(focusedWindowId.map(String.init) ?? "none") focusWorkspace=\(focusedWorkspace)",
        ]
        if let note, !note.isEmpty { result.append("note=\(note)") }
        for monitor in monitors {
            result.append("monitor \(monitor.width)x\(monitor.height)\(monitor.isMain ? " main" : "") active=\(monitor.activeWorkspace)")
        }
        for workspace in workspaces {
            result.append("workspace \(workspace.name) visible=\(workspace.visible) arrangement=\(workspace.arrangement) windows=\(workspace.windowCount) floating=\(workspace.floatingCount)")
        }
        for window in windows {
            result.append("window \(window.id) app=\(window.appBundleId) workspace=\(window.workspace) floating=\(window.floating) fullscreen=\(window.fullscreen) frame=\(window.frame)")
        }
        return result
    }

    var logDetail: String { lines.joined(separator: "; ") }
}

/// User note, bounded and single-line: it lands in the journal verbatim,
/// so newlines (which could forge lifecycle markers) and excess length go.
func sanitizedWrongNote(_ note: String?) -> String? {
    guard let note else { return nil }
    let clean = note
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: "\r", with: " ")
        .trimmingCharacters(in: .whitespaces)
    return clean.isEmpty ? nil : String(clean.prefix(120))
}

/// Wrong markers already in the journal, for doctor: how many, and when
/// the newest was marked. Lines are "<iso8601> wrong <detail>".
func diagnosticWrongMarkers(lines: [String]) -> (count: Int, lastTimestamp: String?) {
    var count = 0
    var last: String?
    for line in lines {
        let parts = line.split(separator: " ", maxSplits: 2)
        guard parts.count >= 2, parts[1] == "wrong" else { continue }
        count += 1
        last = String(parts[0])
    }
    return (count, last)
}

@MainActor
func buildWrongSnapshot(note: String?) -> WrongSnapshot {
    let workspaces = Workspace.all.sorted { $0.name < $1.name }
    var windows: [WrongSnapshot.WindowEntry] = []
    for workspace in workspaces {
        let floatingIds = Set(workspace.floatingWindows.map(\.windowId))
        for window in workspace.allLeafWindowsRecursive + workspace.floatingWindows {
            let rect = window.lastAppliedLayoutPhysicalRect
            windows.append(.init(
                id: window.windowId,
                appBundleId: window.app.rawAppBundleId ?? "unknown",
                workspace: workspace.name,
                floating: floatingIds.contains(window.windowId),
                fullscreen: window.isFullscreen,
                frame: rect.map { "\(Int($0.topLeftX)),\(Int($0.topLeftY)) \(Int($0.width))x\(Int($0.height))" } ?? "unknown",
            ))
        }
    }
    return WrongSnapshot(
        git: gitShortHash,
        mode: activeMode ?? "none",
        enabled: TrayMenuModel.shared.isEnabled,
        focusedWindowId: focus.windowOrNil?.windowId,
        focusedWorkspace: focus.workspace.name,
        note: sanitizedWrongNote(note),
        monitors: sortedMonitors.map {
            .init(width: Int($0.rect.width), height: Int($0.rect.height),
                  isMain: $0.isMain, activeWorkspace: $0.activeWorkspace.name)
        },
        workspaces: workspaces.map {
            .init(name: $0.name, visible: $0.isVisible, arrangement: $0.arrangement.rawValue,
                  windowCount: $0.allLeafWindowsRecursive.count, floatingCount: $0.floatingWindows.count)
        },
        windows: windows.sorted { $0.id < $1.id },
    )
}
