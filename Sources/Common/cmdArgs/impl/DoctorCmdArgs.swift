public struct DoctorCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .doctor,
        allowInConfig: false,
        help: """
            USAGE: doctor [-h|--help]

            Print diagnostics: permissions, monitors, per-app accessibility latency,
            and window manager state. Useful for bug reports and performance triage.

            The report always prints to stdout. Exit code is non-zero when the
            report contains an error: an invalid or unreadable config file, a
            recorded config reload failure, or missing Accessibility permission.
            Warnings (for example a missing config file or a conflicting window
            manager) still exit zero.
            """,
        flags: [:],
        posArgs: [],
    )
}
