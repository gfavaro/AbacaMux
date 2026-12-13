import Common

/// Legacy stub: projects were removed (ADR-018). Use move-node-to-workspace.
struct MoveNodeToProjectCommand: Command {
    let args: MoveNodeToProjectCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> Bool {
        io.err("Projects were removed; use 'move-node-to-workspace' instead of 'move-node-to-project'")
    }
}
