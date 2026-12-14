import AppKit
import Common

struct MoveWorkspaceToMonitorCommand: Command {
    let args: MoveWorkspaceToMonitorCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = true

    func run(_ env: CmdEnv, _ io: CmdIo) async -> Bool {
        guard let target = args.resolveTargetOrReportError(env, io) else { return false }
        let focusedWorkspace = target.workspace
        let prevMonitor = focusedWorkspace.workspaceMonitor

        switch args.target.val.resolve(target.workspace.workspaceMonitor, wrapAround: args.wrapAround) {
            case .success(let targetMonitor):
                if targetMonitor.monitorId_oneBased == prevMonitor.monitorId_oneBased {
                    return true
                }
                if args.swap, !focusedWorkspace.isVisible {
                    return io.err(
                        "Can't swap workspace '\(focusedWorkspace.name)': it is not visible on any display. Show it first, or move it without --swap",
                    )
                }
                if activateWorkspaceOnMonitorPreservingSourceViewport(focusedWorkspace, targetMonitor: targetMonitor,
                                                                      swapDisplaced: args.swap) {
                    // The switch pill shows for this move even from Settings;
                    // the Mapa's own display choice does not run this command.
                    pendingSwitchPillOriginOverride = .moveWorkspaceToMonitor
                    return true
                } else {
                    return io.err(
                        "Can't move workspace '\(focusedWorkspace.name)' to monitor '\(targetMonitor.name)'. workspace-to-monitor-force-assignment doesn't allow it",
                    )
                }
            case .failure(let msg):
                return io.err(msg)
        }
    }
}
