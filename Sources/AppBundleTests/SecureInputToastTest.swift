@testable import AppBundle
import Foundation
import XCTest

final class SecureInputToastTest: XCTestCase {
    func testHolderNameResolvesFromSessionPid() {
        let session: [String: Any] = ["kCGSSessionSecureInputPID": NSNumber(value: 123)]
        XCTAssertEqual(
            secureInputHolderName(session: session) { pid in
                pid == 123 ? ("Terminal", "com.apple.Terminal") : nil
            },
            "Terminal")
    }

    func testHolderNameUnknownWhenNotDetectable() {
        // No session, no key, dead pid, unnamed app: never guess a holder.
        XCTAssertNil(secureInputHolderName(session: nil) { _ in ("Terminal", "com.apple.Terminal") })
        XCTAssertNil(secureInputHolderName(session: [:]) { _ in ("Terminal", "com.apple.Terminal") })
        XCTAssertNil(secureInputHolderName(
            session: ["kCGSSessionSecureInputPID": NSNumber(value: 0)]) { _ in ("Terminal", "com.apple.Terminal") })
        XCTAssertNil(secureInputHolderName(
            session: ["kCGSSessionSecureInputPID": NSNumber(value: 999)]) { _ in nil })
        XCTAssertNil(secureInputHolderName(
            session: ["kCGSSessionSecureInputPID": NSNumber(value: 999)]) { _ in (nil, "com.example") })
    }

    func testLoginwindowIsNotNamedAsHolder() {
        // The session PID can point at loginwindow while another app really
        // holds Secure Input; naming it would send the user to the wrong app.
        XCTAssertNil(secureInputHolderName(
            session: ["kCGSSessionSecureInputPID": NSNumber(value: 405)]) { _ in
                ("loginwindow", "com.apple.loginwindow")
            })
    }

    func testToastBodyNamesHolderAndAction() {
        let named = secureInputToastBody(holderName: "Terminal")
        XCTAssertTrue(named.contains("Terminal is holding Secure Input"))
        XCTAssertTrue(named.contains("Secure Keyboard Entry in Terminal"))
        XCTAssertTrue(named.contains("resume automatically"))
        let unknown = secureInputToastBody(holderName: nil)
        XCTAssertTrue(unknown.contains("An app is holding Secure Input"))
        XCTAssertTrue(unknown.contains("password prompt"))
    }

    func testToastDoesNotSpam() {
        // First sighting in an episode shows; refresh repeats do not.
        XCTAssertEqual(secureInputToastDecision(active: true, holderName: "Terminal", lastToastKey: nil),
                       .show(key: "Terminal"))
        XCTAssertEqual(secureInputToastDecision(active: true, holderName: "Terminal", lastToastKey: "Terminal"),
                       .none)
        // Holder change mid-episode is new information: show once more.
        XCTAssertEqual(secureInputToastDecision(active: true, holderName: "Safari", lastToastKey: "Terminal"),
                       .show(key: "Safari"))
        // Unknown holder still toasts once per episode.
        XCTAssertEqual(secureInputToastDecision(active: true, holderName: nil, lastToastKey: nil),
                       .show(key: ""))
        XCTAssertEqual(secureInputToastDecision(active: true, holderName: nil, lastToastKey: ""), .none)
        // Episode end resets, so the next episode toasts again.
        XCTAssertEqual(secureInputToastDecision(active: false, holderName: nil, lastToastKey: "Terminal"), .reset)
        XCTAssertEqual(secureInputToastDecision(active: false, holderName: nil, lastToastKey: nil), .none)
    }
}
