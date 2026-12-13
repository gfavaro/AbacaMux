import Common

/// The sidebar is retired (mapa-first): `open-sidebar` opens the Mapa, so
/// existing bindings keep working and land on its replacement.
struct OpenSidebarCommand: Command {
    let args: OpenSidebarCmdArgs
    /*conforms*/ let shouldResetClosedWindowsCache = false

    @MainActor
    func run(_ env: CmdEnv, _ io: CmdIo) async throws -> Bool {
        await MapaPanel.shared.toggle()
        return true
    }
}
