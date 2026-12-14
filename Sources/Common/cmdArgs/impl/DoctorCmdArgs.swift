public struct DoctorCmdArgs: CmdArgs {
    /*conforms*/ public var commonState: CmdArgsCommonState
    public init(rawArgs: StrArrSlice) { self.commonState = .init(rawArgs) }
    public static let parser: CmdParser<Self> = .init(
        kind: .doctor,
        allowInConfig: false,
        help: """
            USAGE: doctor [-h|--help] [--json]

            Print diagnostics: permissions, monitors, per-app accessibility latency,
            and window manager state. Useful for bug reports and performance triage.

            The report always prints to stdout. Exit code is non-zero when the
            report contains an error: an invalid or unreadable config file, a
            recorded config reload failure, or missing Accessibility permission.
            Warnings (for example a missing config file or a conflicting window
            manager) still exit zero.

            --json prints a structured summary instead of the text report:
            {schemaVersion, ok, git, configPath, accessibilityTrusted,
            findings, configWarnings, otherWindowManagers, hints,
            workspaceCount, windowCount, focusedWorkspace,
            focusedWindowId}. It contains no window titles. The exit-code
            rule is the same, so scripts can gate on either form.
            """,
        flags: ["--json": trueBoolFlag(\.json)],
        posArgs: [],
    )
    public var json = false
}
