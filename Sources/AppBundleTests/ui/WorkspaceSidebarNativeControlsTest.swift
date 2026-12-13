@testable import AppBundle
import AppKit
import SwiftUI
import XCTest

@MainActor
final class WorkspaceSidebarNativeControlsTest: XCTestCase {
    override func setUp() async throws { setUpWorkspacesForTests() }



    func testSegmentSelectionUsesCurrentScopeIdsAndIgnoresNoSelection() {
        let scopes = [workspaceSidebarDefaultScopeId, workspaceSidebarFocusedScopeId].map {
            WorkspaceSidebarMonitorScopeViewModel(id: $0, displayName: $0, subtitle: nil, systemImageName: "display", isFocusedMonitor: false)
        }
        var selected: String?
        let coordinator = WorkspaceSidebarScopeSegmentedControl(
            scopes: scopes, selectedScopeId: nil, onSelect: { selected = $0 }
        ).makeCoordinator()
        let control = NSSegmentedControl()
        control.segmentCount = 2
        control.selectedSegment = 1
        coordinator.selectScope(control)
        XCTAssertEqual(selected, workspaceSidebarFocusedScopeId)
        coordinator.parent = WorkspaceSidebarScopeSegmentedControl(
            scopes: Array(scopes.reversed()), selectedScopeId: nil, onSelect: { selected = $0 }
        )
        coordinator.selectScope(control)
        XCTAssertEqual(selected, workspaceSidebarDefaultScopeId)
        selected = nil
        control.selectedSegment = -1
        coordinator.selectScope(control)
        XCTAssertNil(selected)
    }

    func testRenameSupportsNativeReplacementAndCommitsOnlyAfterComposition() {
        var name = "Project Alpha"
        var committed = false
        var cancelled = false
        let coordinator = WorkspaceSidebarRenameTextField.Coordinator(
            text: Binding(get: { name }, set: { name = $0 }),
            onCommit: { committed = true }, onCancel: { cancelled = true }, onPanelReady: { _ in }
        )
        let field = NSTextField()
        let editor = NSTextView()
        editor.string = name
        XCTAssertFalse(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.moveLeft(_:))))
        XCTAssertFalse(coordinator.control(field, textView: editor, doCommandBy: #selector(NSTextView.paste(_:))))
        editor.selectedRange = NSRange(location: 8, length: 5)
        editor.insertText("Beta", replacementRange: editor.selectedRange)
        field.stringValue = editor.string
        coordinator.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        XCTAssertEqual(name, "Project Beta")
        XCTAssertTrue(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertTrue(committed)
        XCTAssertTrue(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertTrue(cancelled)
        committed = false
        editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(coordinator.control(field, textView: editor, doCommandBy: #selector(NSResponder.insertNewline(_:))))
        XCTAssertFalse(committed)
    }
}
