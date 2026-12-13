import Common

/// Legacy stub: projects were removed (ADR-018). The command still parses
/// so old bindings/scripts fail with this message instead of a parse error;
/// doctor warns about bindings that use it.
struct ProjectCommand: Command {
    let args: ProjectCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> Bool {
        io.err("Projects were removed; there is one flat workspace list. Remove the 'project' command from your config or script")
    }
}
