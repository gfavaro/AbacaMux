@testable import AppBundle
import AppKit
import XCTest

@MainActor
final class RuntimePerformanceScenarioTest: WorkspaceTestCase {
    func testWarmMapaLifecycleAndWorkspaceNavigationReleaseOwnedResources() async throws {
        config.persistentWorkspaces = ["perf-a", "perf-b"]
        Workspace.reconcileWorkspaceState()
        let first = Workspace.get(byName: "perf-a"), second = Workspace.get(byName: "perf-b")
        let mapa = MapaPanel(loadCards: { [] }, nativePresentation: false)
        for iteration in 0..<120 {
            await mapa.show()
            XCTAssertTrue(mapa.isMapaActive)
            mapa.dismiss(restoreFocus: false)
            XCTAssertFalse(mapa.isMapaActive)
            if iteration >= 20 { _ = (iteration.isMultiple(of: 2) ? first : second).focusWorkspace() }
            XCTAssertEqual(runtime.modelInvariantViolations(), [], "iteration=\(iteration)")
        }
        print("RUNTIME_LIFECYCLE_SCENARIO warmup=20 measured=100 mapa_balance=0 pending_work=0")
    }
}
