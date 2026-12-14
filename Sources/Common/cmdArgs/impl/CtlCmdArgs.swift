public struct CtlCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }

    public enum Action: String, CaseIterable, Sendable {
        case wrong
    }

    public static let parser: CmdParser<Self> = .init(
        kind: .ctl,
        allowInConfig: true,
        help: """
            USAGE: ctl wrong [--note <text>]

            Mark that something looks wrong right now. Appends a title-free
            diagnostic snapshot (workspaces, window ids, app bundle ids,
            geometry, focus, monitors — never window titles, never screen
            capture) to the local diagnostics.log that `doctor` reads, and
            prints the same snapshot. Bind it to a key so the moment is
            captured while it is happening, not reconstructed later.
            """,
        flags: [
            "--note": singleValueSubArgParser(\.note, "<text>") { $0 },
        ],
        posArgs: [newMandatoryPosArgParser(\.action, parseCtlAction, placeholder: Action.unionLiteral)],
    )

    public var action: Lateinit<Action> = .uninitialized
    public var note: String? = nil
}

private func parseCtlAction(i: PosArgParserInput) -> ParsedCliArgs<CtlCmdArgs.Action> {
    .init(parseEnum(i.arg, CtlCmdArgs.Action.self), advanceBy: 1)
}
