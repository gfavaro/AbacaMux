import AppKit
import Common

/// The palette fused into the Mapa: its shortcut and command now open the
/// fullscreen schematic overview, where typing still filters by
/// workspace/app/title. `--group-by-workspace`/`--recent` are accepted for
/// config compatibility; the Mapa always groups by monitor.
struct PaletteCommand: Command {
    let args: PaletteCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        await MapaPanel.shared.toggle()
        return true
    }
}
