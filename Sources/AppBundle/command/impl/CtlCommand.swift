import Common
import Foundation

struct CtlCommand: Command {
    let args: CtlCmdArgs
    /*conforms*/ var shouldResetClosedWindowsCache: Bool { args.action.val == .sticky || args.action.val == .ignore }
    /// wrong/tour need no layout pass; sticky/ignore mutate the tree.
    var isQuery: Bool { args.action.val == .wrong || args.action.val == .tour || args.action.val == .warp }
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
            case .warp:
                guard args.note == nil else {
                    return io.err("--note is only available for ctl wrong")
                }
                guard case .cmd(let command) = parseCommand("move-mouse window-force-center") else {
                    return io.err("move-mouse unavailable")
                }
                return try await [command].runCmdSeq(env, io)
            case .sticky, .ignore:
                guard args.note == nil else {
                    return io.err("--note is only available for ctl wrong")
                }
                // Env target first (window rules), else focus. Direct
                // lookup, not LiveFocus: an ignored window has no
                // workspace focus to resolve through.
                guard let window = env.windowId.flatMap({ Window.get(byId: $0) }) ?? focus.windowOrNil else {
                    return io.err(noWindowIsFocused)
                }
                if args.action.val == .sticky {
                    guard toggleSticky(window) else { return io.err("Window doesn't belong to any workspace") }
                    io.out(window.isSticky ? "Sticky: window follows workspace switches on this display." : "Sticky off.")
                } else {
                    guard try await toggleIgnored(window) else { return io.err("Window doesn't belong to any workspace") }
                    io.out(window.isIgnoredByRule ? "Ignored: window is unmanaged." : "Ignored off: window relayouted.")
                }
                return true
        }
    }
}
