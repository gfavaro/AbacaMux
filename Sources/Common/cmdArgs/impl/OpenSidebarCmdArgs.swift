public struct OpenSidebarCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .openSidebar,
        allowInConfig: true,
        help: """
        USAGE: open-sidebar

        Opens the Mapa (the sidebar was retired; this binding now lands on
        its fullscreen schematic replacement).
        """,
        flags: [:],
        posArgs: [],
    )
}
