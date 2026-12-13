import AppKit
import Common

struct MoveWorkspaceOrderCommand: Command {
    let args: MoveWorkspaceOrderCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async -> Bool {
        guard let target = args.resolveTargetOrReportError(env, io) else { return false }
        let direction = args.direction.val == .up ? "up" : "down"
        guard moveWorkspaceInOrder(target.workspace, by: args.direction.val == .up ? -1 : 1) else {
            // At the end of the movable run, or a persistent workspace with a fixed
            // slot: report failure instead of claiming a move that did not happen.
            io.err("Workspace '\(target.workspace.name)' cannot move \(direction) in its project's order")
            return false
        }
        return true
    }
}
