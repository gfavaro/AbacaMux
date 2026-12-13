import AppKit
import Common
import HotKey
import TOMLKit

struct SequenceBinding: Equatable, Sendable {
    /// Ordered keys pressed in succession (e.g. `g-w-1` -> [g, w, 1]).
    /// The parser guarantees at least two keys; the accessors below stay
    /// optional so a programmatically built empty path cannot crash.
    let path: [Key]
    let commands: [any Command]
    let descriptionWithKeyNotation: String

    var prefix: Key? { path.first }
    var key: Key? { path.last }

    static func == (lhs: SequenceBinding, rhs: SequenceBinding) -> Bool {
        lhs.path == rhs.path &&
            lhs.descriptionWithKeyNotation == rhs.descriptionWithKeyNotation &&
            lhs.commands.count == rhs.commands.count &&
            zip(lhs.commands, rhs.commands).allSatisfy { $0.equals($1) }
    }
}

/// Try to parse a binding as a sequence (e.g. `esc-h` or `g-w-1`).
/// Every segment is a plain key: modifiers are only allowed as the leading
/// segments of a chord (`cmd-g`), never as a sequence step (`g-cmd-w`), and
/// Backspace is reserved for stepping back one layer mid-sequence, so it
/// cannot be a step either. Empty segments (`g--w`, `-g-w`, `g-w-`) are
/// rejected instead of being silently dropped.
func tryParseSequenceBinding(
    _ raw: String,
    _ backtrace: TomlBacktrace,
    _ mapping: [String: Key]
) -> ParsedToml<[Key]> {
    let rawKeys = raw.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
    guard rawKeys.count >= 2 else {
        return .failure(.semantic(backtrace, "Sequence bindings require at least two keys separated by '-'"))
    }
    if rawKeys.contains(where: \.isEmpty) {
        return .failure(.semantic(backtrace, "Empty key segment in '\(raw)' binding; check for a leading, trailing or doubled '-'"))
    }

    // If the first part is a known modifier, this is a chord binding, not a sequence
    if modifiersMap[rawKeys[0]] != nil {
        return .failure(.semantic(backtrace, "'\(raw)' is a chord binding, not a sequence"))
    }

    var path: [Key] = []
    for (segment, name) in rawKeys.enumerated() {
        if segment > 0, modifiersMap[name] != nil {
            return .failure(.semantic(backtrace, "'\(name)' is a modifier and cannot be a sequence step in '\(raw)'; sequence steps are plain keys (write modifiers first for a chord, e.g. 'cmd-\(rawKeys[0])')"))
        }
        guard let key = mapping[name] else {
            let what = segment == 0 ? "prefix key" : "key"
            return .failure(.semantic(backtrace, "Can't parse the \(what) '\(name)' in '\(raw)' binding"))
        }
        if key == .delete {
            return .failure(.semantic(backtrace, "Backspace is reserved for stepping back one layer mid-sequence and cannot be a step in '\(raw)'"))
        }
        path.append(key)
    }
    return .success(path)
}
