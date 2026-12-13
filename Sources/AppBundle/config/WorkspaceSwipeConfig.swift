import TOMLKit
import Common

enum WorkspaceSwipeAxis: String, Equatable { case vertical, horizontal }

struct WorkspaceSwipeConfig: Equatable, ConvenienceCopyable {
    /// On by default, matching the starter config: it needs macOS Mission
    /// Control on three fingers (Setup Check flags the mismatch) and is
    /// harmless when the gesture is assigned elsewhere.
    var enabled = true
    /// Horizontal by default, like macOS Spaces, leaving the vertical
    /// bottom-to-top swipe for the Mapa (`[mapa] gesture`).
    var axis: WorkspaceSwipeAxis = .horizontal
}

private let workspaceSwipeParser: [String: any ParserProtocol<WorkspaceSwipeConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
    "axis": Parser(\.axis) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            WorkspaceSwipeAxis(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: vertical, horizontal"))
        }
    },
]

func parseWorkspaceSwipe(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> WorkspaceSwipeConfig {
    parseTable(raw, WorkspaceSwipeConfig(), workspaceSwipeParser, backtrace, &errors)
}
