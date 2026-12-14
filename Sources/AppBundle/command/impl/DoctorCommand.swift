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
        // --json keeps both rules and only changes the shape.
        if args.json {
            guard let json = JSONEncoder.winMuxDefault.encodeToString(report.summary) else {
                return io.err("error[internal]: Failed to encode doctor summary")
            }
            io.out(json)
        } else {
            io.out(report.text)
        }
        return !report.hasError
    }
}
