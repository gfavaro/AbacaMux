private let agent_help = """
    EXPERIMENTAL: agent-oriented layout JSON, kept for agent-driven
    workflows. The format may change; read `agent skill` first.

    USAGE: agent [-h|--help] query [--path <path>] [--no-titles] [--json]
       OR: agent [-h|--help] check --path <path> [--json]
       OR: agent [-h|--help] apply --path <path> [--dry-run] [--json]
       OR: agent [-h|--help] skill

    query prints the snapshot JSON to stdout, or writes it to --path
    (stdout stays empty then). --no-titles omits window titles and tab
    titles from the snapshot (titlesIncluded: false), like `state`.
    check validates without changing anything. apply validates, then
    applies; --dry-run validates and reports without applying.
    --json on check/apply prints a machine-readable receipt
    {ok, action, dryRun, schemaVersion, operations, layoutWorkspaces,
    worldId}; validation failures print {ok: false, errors: [...]} to
    stderr. Without --json, check prints OK and a successful apply
    prints nothing. Exit code is 0 on success, 1 on any failure;
    stderr errors carry a stable code prefix, e.g. error[stale-world]:.
    """

public struct AgentCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    fileprivate init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .agent,
        allowInConfig: false,
        help: agent_help,
        flags: [
            "--path": singleValueSubArgParser(\.path, "<path>") { $0 },
            "--json": trueBoolFlag(\.json),
            "--dry-run": trueBoolFlag(\.dryRun),
            "--no-titles": trueBoolFlag(\.noTitles),
        ],
        posArgs: [newMandatoryPosArgParser(\.subcommand, parseAgentSubcommand, placeholder: AgentSubcommand.unionLiteral)],
    )

    public var subcommand: Lateinit<AgentSubcommand> = .uninitialized
    public var path: String? = nil
    public var json = false
    public var dryRun = false
    public var noTitles = false
}

public enum AgentSubcommand: String, CaseIterable, Equatable, Sendable {
    case query
    case check
    case apply
    case skill
}

func parseAgentCmdArgs(_ args: StrArrSlice) -> ParsedCmd<AgentCmdArgs> {
    parseSpecificCmdArgs(AgentCmdArgs(rawArgs: args), args)
        .filter("--path is mandatory for 'check' and 'apply'") {
            switch $0.subcommand.val {
                case .check, .apply: $0.path != nil
                case .query, .skill: true
            }
        }
        .filter("--path is incompatible with 'skill'") {
            $0.subcommand.val != .skill || $0.path == nil
        }
        .filter("--no-titles is only valid for 'query'") {
            !$0.noTitles || $0.subcommand.val == .query
        }
        .filter("--dry-run is only valid for 'apply' (check is already a dry run)") {
            !$0.dryRun || $0.subcommand.val == .apply
        }
        .filter("--json is incompatible with 'skill'") {
            !$0.json || $0.subcommand.val != .skill
        }
}

private func parseAgentSubcommand(i: PosArgParserInput) -> ParsedCliArgs<AgentSubcommand> {
    .init(parseEnum(i.arg, AgentSubcommand.self), advanceBy: 1)
}
