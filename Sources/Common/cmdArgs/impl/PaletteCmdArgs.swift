public struct PaletteCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public var recent = false
    public var groupByWorkspace = false
    public static let parser: CmdParser<Self> = .init(
        kind: .palette,
        allowInConfig: true,
        help: """
            USAGE: palette [-h|--help] [--group-by-workspace] [--recent]

            Toggle the Mapa: fullscreen schematic overview of all workspaces,
            grouped by monitor. Type to filter by workspace, app or window
            title; arrows select a card; Enter enters the space or focuses
            the matched window; F2 renames; Esc closes. (The palette fused
            into the Mapa; --group-by-workspace/--recent are accepted for
            compatibility.)
            """,
        flags: ["--group-by-workspace": trueBoolFlag(\.groupByWorkspace), "--recent": trueBoolFlag(\.recent)],
        posArgs: [],
    )
}
