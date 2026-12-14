import TOMLKit

func parseMenuBar(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace,
                  _ errors: inout [TomlParseError]) -> MenuBarConfig {
    parseTable(raw, MenuBarConfig(), [
        "indicator": Parser(\.indicator) { raw, trace in
            parseString(raw, trace).flatMap {
                MenuBarIndicator(rawValue: $0).orFailure(.semantic(trace, "Expected icon, workspace or all-displays"))
            }
        },
        "icon-appearance": Parser(\.iconAppearance) { raw, trace in
            parseString(raw, trace).flatMap {
                MenuBarIconAppearance(rawValue: $0).orFailure(.semantic(trace, "Expected color or monochrome"))
            }
        },
        "workspace-list": Parser(\.workspaceList) { raw, trace in
            parseString(raw, trace).flatMap {
                MenuBarWorkspaceList(rawValue: $0).orFailure(.semantic(trace, "Expected occupied-first-empty or all"))
            }
        },
        "hints": Parser(\.hints) { raw, trace in
            parseString(raw, trace).flatMap {
                MenuBarHints(rawValue: $0).orFailure(.semantic(trace, "Expected compact, full or off"))
            }
        },
    ], backtrace, &errors)
}
