import Common
import Foundation

struct CtlCommand: Command {
    let args: CtlCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false
    /// Marking wrong only journals a snapshot; no layout/UI pass.
    let isQuery = true
    /// Injectable for tests; nil writes the real diagnostics.log.
    var logUrl: URL? = nil

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        switch args.action.val {
            case .wrong:
                let snapshot = buildWrongSnapshot(note: args.note)
                let log = LocalDiagnosticLog(url: logUrl ?? LocalDiagnosticLog.standardUrl)
                if logUrl != nil || !isUnitTest {
                    log.append(event: "wrong", detail: snapshot.logDetail)
                }
                io.out("Marked wrong. Title-free snapshot appended to \(log.url.path):")
                snapshot.lines.forEach { io.out("  \($0)") }
                return true
            case .tour:
                guard args.note == nil else {
                    return io.err("--note is only available for ctl wrong")
                }
                FirstRunOnboarding.requestTour()
                openSettingsGeneralPage()
                io.out("Setup tour opened in Settings > General (schematic preview; nothing moves until Arrange).")
                return true
        }
    }
}
