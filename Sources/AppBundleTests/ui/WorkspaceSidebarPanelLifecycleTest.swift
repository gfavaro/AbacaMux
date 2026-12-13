@testable import AppBundle
import XCTest

/// Mapa-first: the sidebar surface is retired, so refresh never creates or
/// shows a panel, whatever the legacy `[workspace-sidebar]` config says.
/// (The panel lifecycle tests that lived here went with the surface; the
/// remaining sidebar code serves labels, chrome theme and Settings.)
@MainActor
final class WorkspaceSidebarPanelLifecycleTest: WorkspaceTestCase {
    func testRefreshNeverCreatesSidebarPanels() {
        config.workspaceSidebar.enabled = true
        config.workspaceSidebar.alwaysExpanded = true
        WorkspaceSidebarPanel.refreshAll()
        WorkspaceSidebarPanel.refreshAll(on: sortedMonitors)
        XCTAssertTrue(WorkspaceSidebarPanel.visiblePanels.isEmpty)
        XCTAssertNil(WorkspaceSidebarPanel.panel(for: workspaceSidebarMonitorScopeId(for: mainMonitor)))
    }
}
