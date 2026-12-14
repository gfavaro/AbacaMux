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
    /// How easily a swipe commits: 1.0 is the calibrated default, higher
    /// commits with less travel or a slower flick, lower needs more.
    var sensitivity = 1.0
}

private let workspaceSwipeParser: [String: any ParserProtocol<WorkspaceSwipeConfig>] = [
    "enabled": Parser(\.enabled, parseBool),
    "axis": Parser(\.axis) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            WorkspaceSwipeAxis(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: vertical, horizontal"))
        }
    },
    "sensitivity": Parser(\.sensitivity) { raw, backtrace in
        parseDouble(raw, backtrace).filter(.semantic(backtrace, "Must be between 0.5 and 2.0")) {
            $0.isFinite && (0.5 ... 2.0).contains($0)
        }
    },
]

func parseWorkspaceSwipe(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> WorkspaceSwipeConfig {
    parseTable(raw, WorkspaceSwipeConfig(), workspaceSwipeParser, backtrace, &errors)
}
