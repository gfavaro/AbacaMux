import TOMLKit
import Common

/// Mapa is AbacaMux's fullscreen schematic workspace overview (mapa-first;
/// the sidebar and the separate palette surface are retired). Color comes
/// from the shared chrome theme: root `accent-color` (or the system accent)
/// plus the `chrome-style` surface settings — there is no separate Mapa
/// palette to keep in sync.
enum MapaGesture: String, Equatable { case off, vertical, horizontal }

struct MapaConfig: Equatable, ConvenienceCopyable {
    /// Reveal the Mapa by hovering a display edge. Off by default: the
    /// keyboard (the old palette shortcut) is the primary trigger.
    var hoverTrigger = false
    /// Three-finger swipe axis that opens the Mapa, Mission Control style.
    /// Off by default so it cannot collide with `[workspace-swipe]` or the
    /// Labs scrolling strip; set `vertical` once workspace swipes move to
    /// `axis = 'horizontal'`. Doctor warns on a same-axis collision.
    var gesture: MapaGesture = .off
}

private let mapaParser: [String: any ParserProtocol<MapaConfig>] = [
    "hover-trigger": Parser(\.hoverTrigger, parseBool),
    "gesture": Parser(\.gesture) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            MapaGesture(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: off, vertical, horizontal"))
        }
    },
]

func parseMapa(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> MapaConfig {
    parseTable(raw, MapaConfig(), mapaParser, backtrace, &errors)
}
