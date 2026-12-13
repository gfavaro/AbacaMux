import AppKit
import Common

struct ListModesCommand: Command {
    let isQuery = true
    let args: ListModesCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) -> Bool {
        // Disabled means no mode is active; doctor reports that as "none",
        // so --current must not claim `main` is active.
        let modes: [String] = args.current ? [activeMode ?? "none"] : config.modes.keys.sorted()
        let jsonModes: [String] = args.current ? (activeMode.map { [$0] } ?? []) : modes
        return switch true {
            case args.outputOnlyCount:
                io.out("\(modes.count)")
            case args.json:
                JSONEncoder.winMuxDefault.encodeToString(jsonModes.map { ["mode-id": $0] }).map(io.out)
                    ?? io.err("Failed to encode JSON")
            default:
                io.out(modes)
        }
    }
}
