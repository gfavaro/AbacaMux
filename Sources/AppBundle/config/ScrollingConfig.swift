import Common
import TOMLKit

/// How the strip scrolls when focus moves to a column.
enum ScrollingCenterMode: String, CaseIterable {
    /// Scroll only as far as needed to show the column.
    case never
    /// Centre the column when it would otherwise be partly off screen.
    case onOverflow = "on-overflow"
    /// Always centre the focused column.
    case always
}

/// The Scrolling arrangement's strip, as StripMuxX has it.
struct ScrollingConfig: ConvenienceCopyable, Equatable {
    /// A new column's width, as a share of the usable strip width.
    var columnWidth = 0.5
    /// How much of an offscreen column remains visible at the display edge.
    var edgePreview = 14
    /// The widths `scrolling-width next` and `previous` step through.
    var widthPresets = [1.0 / 3.0, 0.5, 0.7, 1.0]
    var centerFocusedColumn = ScrollingCenterMode.never
    /// The map of the strip shown while it is panned, and by `scrolling-minimap`.
    var minimapEnabled = true
}

/// Experimental features behind an explicit opt-in. Scrolling + minimap
/// (and the workspace swipe that pans/switches with it) is Labs: off by
/// default, with no menu, Settings or gesture surface and no event tap
/// cost. A config that already uses Scrolling (bindings, a Scrolling
/// default or per-workspace layout, or a `[scrolling]` table) keeps it
/// on until the key is set explicitly; see `parseConfig`.
struct LabsConfig: ConvenienceCopyable, Equatable {
    /// `[labs] scrolling-minimap`; nil means "infer from existing use".
    var scrollingMinimap: Bool?
    /// `[labs] swipe-scrub`: the switch pill follows the fingers during a
    /// horizontal workspace swipe and swiping back cancels the preview.
    /// Explicit opt-in only, off by default, never inferred.
    var swipeScrub = false
    /// `[labs] center-floats`: `layout floating` centres the window on
    /// its display's visible rect, preserving its floating size.
    /// Explicit opt-in only, off by default, never inferred.
    var centerFloats = false
    /// `[labs] dim-inactive-displays`: a subtle dark wash over every
    /// display except the focused workspace's. Explicit opt-in only, off
    /// by default, never inferred.
    var dimInactiveDisplays = false
    /// `[labs] focus-follows-mouse`: resting the pointer on a tile for
    /// ~150ms focuses it, with the exception list in GlobalObserver.
    /// Nil means "infer from the legacy root `focus-follows-mouse` key",
    /// so an existing config that opted in keeps working and an explicit
    /// Labs value wins both ways.
    var focusFollowsMouse: Bool?
    /// `[labs] shake-to-toggle-tiling`: shaking a dragged window toggles
    /// floating/tiling. Nil means "infer from the legacy root
    /// `enable-shake-to-toggle-tiling` key", so an existing config that
    /// explicitly opted in keeps working and an explicit Labs value wins
    /// both ways. Absent both, it is off.
    var shakeToToggleTiling: Bool?
    /// Legacy `[labs] disable-native-fullscreen` /
    /// `native-fullscreen-allow-apps`: the Labs feature was removed
    /// (native fullscreen is discoverable in the Mapa instead).
    /// Keys still parse so an old config loads; doctor warns.
    var legacyDisableNativeFullscreen: Bool?
    var legacyNativeFullscreenAllowApps: [String]?
}

func parseLabs(_ raw: TOMLValueConvertible, _ trace: TomlBacktrace, _ errors: inout [TomlParseError]) -> LabsConfig {
    parseTable(raw, LabsConfig(), [
        "scrolling-minimap": Parser(\.scrollingMinimap) { raw, trace in
            parseBool(raw, trace).map { Optional($0) }
        },
        "swipe-scrub": Parser(\.swipeScrub, parseBool),
        "center-floats": Parser(\.centerFloats, parseBool),
        "dim-inactive-displays": Parser(\.dimInactiveDisplays, parseBool),
        "focus-follows-mouse": Parser(\.focusFollowsMouse) { raw, trace in
            parseBool(raw, trace).map { Optional($0) }
        },
        "shake-to-toggle-tiling": Parser(\.shakeToToggleTiling) { raw, trace in
            parseBool(raw, trace).map { Optional($0) }
        },
        "disable-native-fullscreen": Parser(\.legacyDisableNativeFullscreen) { raw, trace in
            parseBool(raw, trace).map { Optional($0) }
        },
        "native-fullscreen-allow-apps": Parser(\.legacyNativeFullscreenAllowApps) { raw, trace in
            parseArrayOfStrings(raw, trace).map { Optional($0) }
        },
    ], trace, &errors)
}

let labsScrollingMinimapOffMessage =
    "Scrolling + minimap is an experimental Labs feature and is off; enable it in Settings \u{2192} Windows & Layout \u{2192} Labs, or set [labs] scrolling-minimap = true"

/// Commands that only exist for the Labs Scrolling strip.
func isScrollingLabsCommand(_ command: any Command) -> Bool {
    switch command {
        case is ScrollingFocusCommand, is ScrollingMoveCommand, is ScrollingCenterCommand,
             is ScrollingPanCommand, is ScrollingWidthCommand, is ScrollingMinimapCommand,
             is ScrollingPinCommand:
            true
        case let layout as WorkspaceLayoutCommand:
            layout.args.layouts.val.contains(.scrolling)
        default:
            false
    }
}

func parseScrolling(_ raw: TOMLValueConvertible, _ trace: TomlBacktrace, _ errors: inout [TomlParseError]) -> ScrollingConfig {
    parseTable(raw, ScrollingConfig(), [
        "column-width": Parser(\.columnWidth) { raw, trace in
            parseDouble(raw, trace).filter(.semantic(trace, "Must be between 0.1 and 1.0")) { (0.1...1).contains($0) }
        },
        "width-presets": Parser(\.widthPresets) { raw, trace in
            parseArrayOfDoubles(raw, trace).filter(.semantic(trace, "Expected ascending widths between 0.1 and 1.0")) {
                !$0.isEmpty && $0.allSatisfy { $0.isFinite && (0.1...1).contains($0) } && zip($0, $0.dropFirst()).allSatisfy(<)
            }
        },
        "edge-preview": Parser(\.edgePreview) { raw, trace in
            parseInt(raw, trace).filter(.semantic(trace, "Must be between 0 and 40 points")) { (0...40).contains($0) }
        },
        "minimap-enabled": Parser(\.minimapEnabled, parseBool),
        "center-focused-column": Parser(\.centerFocusedColumn) { raw, trace in
            parseString(raw, trace).flatMap {
                ScrollingCenterMode(rawValue: $0).orFailure(.semantic(trace, "Expected never, on-overflow or always"))
            }
        },
    ], trace, &errors)
}

private func parseArrayOfDoubles(_ raw: TOMLValueConvertible, _ trace: TomlBacktrace) -> ParsedToml<[Double]> {
    parseTomlArray(raw, trace).flatMap { values in
        values.enumerated().mapAllOrFailure { index, value in parseDouble(value, trace + .index(index)) }
    }
}

func parseDouble(_ raw: TOMLValueConvertible, _ trace: TomlBacktrace) -> ParsedToml<Double> {
    (raw.double ?? raw.int.map(Double.init)).orFailure(expectedActualTypeError(expected: .double, actual: raw.type, trace))
}
