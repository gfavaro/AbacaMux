import TOMLKit
import Common

/// Mapa is AbacaMux's fullscreen schematic workspace overview (mapa-first;
/// the sidebar and the separate palette surface are retired). Color comes
/// from the shared chrome theme: root `accent-color` (or the system accent)
/// plus the `chrome-style` surface settings — there is no separate Mapa
/// palette to keep in sync.
enum MapaGesture: String, Equatable { case off, vertical, horizontal }

/// A Mapa-local shortcut such as `cmd-r` (the rename default), `cmd-shift-r`
/// or `f2`. Modifiers are `cmd`, `ctrl`, `alt`, `shift`; the key is a single
/// character or an F-key (`f1`...`f19`). Parsed once from config so the panel
/// only compares modifier sets and the typed key.
struct MapaShortcut: Equatable {
    enum Modifier: String, CaseIterable { case cmd, ctrl, alt, shift }
    let modifiers: Set<Modifier>
    let key: String

    static func parse(_ raw: String) -> MapaShortcut? {
        let parts = raw.lowercased().split(separator: "-").map(String.init)
        guard let key = parts.last, !key.isEmpty else { return nil }
        let modifierParts = parts.dropLast()
        var modifiers = Set<Modifier>()
        for part in modifierParts {
            guard let modifier = Modifier(rawValue: part), modifiers.insert(modifier).inserted else { return nil }
        }
        let isFunctionKey = key.hasPrefix("f") && Int(key.dropFirst()).map { (1...19).contains($0) } == true
        guard key.count == 1 || isFunctionKey else { return nil }
        // A bare letter would fight typing-to-filter; bare F-keys are fine.
        guard !modifiers.isEmpty || isFunctionKey else { return nil }
        return MapaShortcut(modifiers: modifiers, key: key)
    }

    var notation: String {
        (Modifier.allCases.filter(modifiers.contains).map(\.rawValue) + [key]).joined(separator: "-")
    }
}

struct MapaConfig: Equatable, ConvenienceCopyable {
    /// Reveal the Mapa by hovering a display edge. Off by default: the
    /// keyboard (the old palette shortcut) is the primary trigger.
    var hoverTrigger = false
    /// Three-finger swipe axis that opens the Mapa, Mission Control style:
    /// vertical bottom-to-top by default, while workspace swipes run
    /// horizontally (the macOS arrangement), so the axes do not collide.
    /// In a Scrolling workspace left/right still pans the strip. Doctor
    /// warns on a same-axis collision, and workspace swipes win that axis.
    var gesture: MapaGesture = .vertical
    /// Shortcut that renames the selected workspace inside the Mapa.
    /// F2 always works too; double-clicking the workspace name also renames.
    var renameShortcut = "cmd-r"

    var parsedRenameShortcut: MapaShortcut {
        MapaShortcut.parse(renameShortcut) ?? MapaShortcut(modifiers: [.cmd], key: "r")
    }
}

private let mapaParser: [String: any ParserProtocol<MapaConfig>] = [
    "hover-trigger": Parser(\.hoverTrigger, parseBool),
    "gesture": Parser(\.gesture) { raw, backtrace in
        parseString(raw, backtrace).flatMap {
            MapaGesture(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: off, vertical, horizontal"))
        }
    },
    "rename-shortcut": Parser(\.renameShortcut) { raw, backtrace in
        parseString(raw, backtrace).flatMap { value in
            MapaShortcut.parse(value) != nil
                ? .success(value.lowercased())
                : .failure(.semantic(backtrace, "Expected a shortcut like 'cmd-r', 'cmd-shift-r' or 'f2' (modifiers cmd/ctrl/alt/shift plus one key; a bare letter needs a modifier)"))
        }
    },
]

func parseMapa(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> MapaConfig {
    parseTable(raw, MapaConfig(), mapaParser, backtrace, &errors)
}
