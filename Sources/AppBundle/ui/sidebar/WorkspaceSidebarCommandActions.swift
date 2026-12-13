import Foundation
import AppKit

@MainActor
func openWorkspaceSidebarFromCommand() {
    // Mapa-first: every former sidebar entry point opens the Mapa.
    guard TrayMenuModel.shared.isEnabled else { return }
    Task { @MainActor in await MapaPanel.shared.toggle() }
}
@MainActor
func closeWorkspaceSidebarFromCommand(_ panel: WorkspaceSidebarPanel) {
    panel.endInlineTextEditing()
    panel.cancelHoverReveal()
    panel.cancelCollapse()
    if !config.workspaceSidebar.alwaysExpanded {
        NotificationCenter.default.post(name: workspaceSidebarWillCollapseNotification, object: panel)
    }
    panel.commandExpansionLocksCollapse = false
    panel.shouldLockNextSidebarSearchExpansion = false
    panel.bufferedCommandSidebarSearchKeys = []
    panel.removeCommandMouseUnlockMonitors()
    panel.animateVisibleSidebarWidth(workspaceSidebarRestingWidth(config.workspaceSidebar), animation: MotionToken.panel)
    panel.state.isExpanded = config.workspaceSidebar.alwaysExpanded
    panel.updateMousePassthrough()
}

@MainActor
private func installWorkspaceSidebarCommandMouseUnlockMonitor(_ panel: WorkspaceSidebarPanel) {
    panel.removeCommandMouseUnlockMonitors()
    panel.commandMouseUnlockPoint = mouseLocation
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak panel] in
        guard let panel, panel.commandExpansionLocksCollapse else { return }
        let localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak panel] event in
            Task { @MainActor in
                panel?.unlockCommandSidebarExpansionIfMouseMoved()
            }
            return event
        }
        let globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { [weak panel] _ in
            Task { @MainActor in
                panel?.unlockCommandSidebarExpansionIfMouseMoved()
            }
        }
        panel.commandMouseUnlockMonitors = [localMonitor, globalMonitor].compactMap { $0 }
    }
}

private let workspaceSidebarCommandMouseUnlockDistance: CGFloat = 1

extension WorkspaceSidebarPanel {
    func removeCommandMouseUnlockMonitors() {
        for monitor in commandMouseUnlockMonitors { NSEvent.removeMonitor(monitor) }
        commandMouseUnlockMonitors = []
        commandMouseUnlockPoint = nil
    }

    @MainActor
    func unlockCommandSidebarExpansionIfMouseMoved() {
        guard commandExpansionLocksCollapse,
              let origin = commandMouseUnlockPoint
        else { return }
        let current = mouseLocation
        guard hypot(current.x - origin.x, current.y - origin.y) > workspaceSidebarCommandMouseUnlockDistance else { return }
        commandExpansionLocksCollapse = false
        shouldLockNextSidebarSearchExpansion = false
        inlineTextEditingLocksExpansion = false
        removeCommandMouseUnlockMonitors()
        updateHoverStateFromMousePosition()
    }
}
