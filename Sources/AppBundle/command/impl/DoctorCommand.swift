import AppKit
import Common

struct DoctorCommand: Command {
    let args: DoctorCmdArgs
    /// Injectable for tests; nil reads the live Accessibility trust state.
    var accessibilityTrusted: Bool? = nil
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        let report = await buildDiagnosticsReport(
            accessibilityTrusted: accessibilityTrusted ?? AXIsProcessTrusted(),
        )
        // The report always goes to stdout; the exit code carries the
        // verdict so scripts can gate on it without parsing the text.
        io.out(report.text)
        return !report.hasError
    }
}
