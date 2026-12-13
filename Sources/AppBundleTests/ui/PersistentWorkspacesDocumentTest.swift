@testable import AppBundle
import TOMLKit
import XCTest

final class PersistentWorkspacesDocumentTest: XCTestCase {
    private func persistent(_ text: String) throws -> [String] {
        try TOMLTable(string: text)["persistent-workspaces"]?.array?.compactMap(\.string) ?? []
    }

    func testPinningANameAppendsAfterExistingEntriesWithoutResorting() throws {
        let text = "persistent-workspaces = [\"5\", \"Notes\"]\n"
        let result = PersistentWorkspacesDocument.pinning(name: "Code", in: text)
        XCTAssertEqual(try persistent(result), ["5", "Notes", "Code"])
        _ = try TOMLTable(string: result)
    }

    func testPinningANameAddsTheKeyWhenAbsentOrEmpty() throws {
        for text in ["config-version = 2\n", "persistent-workspaces = []\n"] {
            let result = PersistentWorkspacesDocument.pinning(name: "Code", in: text)
            XCTAssertEqual(try persistent(result), ["Code"], text)
            _ = try TOMLTable(string: result)
        }
    }

    func testPinningANamePreservesComments() throws {
        let text = "# keep me\npersistent-workspaces = [\"Mail\"] # my slots\n"
        let result = PersistentWorkspacesDocument.pinning(name: "Code", in: text)
        XCTAssertTrue(result.contains("# keep me"), result)
        XCTAssertTrue(result.contains("# my slots"), result)
        XCTAssertEqual(try persistent(result), ["Mail", "Code"])
    }

    func testPinningAnAlreadyListedOrInvalidNameChangesNothing() {
        let text = "persistent-workspaces = [ 'Code' ] # as written\n"
        XCTAssertEqual(PersistentWorkspacesDocument.pinning(name: "Code", in: text), text)
        for name in ["next", "_Code", "two words", "a,b", "-Code", ""] {
            XCTAssertEqual(PersistentWorkspacesDocument.pinning(name: name, in: text), text, name)
        }
    }

    func testPinningUpToKeepsSlotsAndNamedEntries() throws {
        let result = PersistentWorkspacesDocument.pinning(upTo: 3, in: "persistent-workspaces = [\"5\", \"Notes\"]\n")
        XCTAssertEqual(try persistent(result), ["1", "2", "3", "5", "Notes"])
        XCTAssertEqual(PersistentWorkspacesDocument.persistentNames(in: result), ["1", "2", "3", "5", "Notes"])
    }
}
