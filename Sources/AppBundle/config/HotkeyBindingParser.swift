import AppKit
import Common
import HotKey
import TOMLKit

func parseBindings(
    _ raw: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError],
    _ mapping: [String: Key]
) -> (chordBindings: [String: HotkeyBinding], sequenceBindings: [String: SequenceBinding]) {
    guard let rawTable = raw.table else {
        errors += [expectedActualTypeError(expected: .table, actual: raw.type, backtrace)]
        return ([:], [:])
    }
    var chordResult: [String: HotkeyBinding] = [:]
    var seqResult: [String: SequenceBinding] = [:]
    for (binding, rawCommand): (String, TOMLValueConvertible) in rawTable {
        let backtrace = backtrace + .key(binding)
        if parseSequenceBindingIfPresent(binding, rawCommand, backtrace, mapping, errors: &errors, result: &seqResult) {
            continue
        }
        parseChordBinding(binding, rawCommand, backtrace, mapping, errors: &errors, result: &chordResult)
    }
    rejectConflictingSequences(&seqResult, backtrace, &errors)
    return (chordResult, seqResult)
}

func parseBinding(_ raw: String, _ backtrace: TomlBacktrace, _ mapping: [String: Key]) -> ParsedToml<(NSEvent.ModifierFlags, Key)> {
    let rawKeys = raw.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
    if rawKeys.contains(where: \.isEmpty) {
        return .failure(.semantic(backtrace, "Empty key segment in '\(raw)' binding; check for a leading, trailing or doubled '-'"))
    }
    let modifiers: ParsedToml<NSEvent.ModifierFlags> = rawKeys.dropLast()
        .mapAllOrFailure {
            modifiersMap[$0].orFailure(.semantic(backtrace, "Can't parse modifiers in '\(raw)' binding"))
        }
        .map { NSEvent.ModifierFlags($0) }
    let key: ParsedToml<Key> = rawKeys.last.flatMap { mapping[$0] }
        .orFailure(.semantic(backtrace, "Can't parse the key in '\(raw)' binding"))
    return modifiers.flatMap { modifiers -> ParsedToml<(NSEvent.ModifierFlags, Key)> in
        key.flatMap { key -> ParsedToml<(NSEvent.ModifierFlags, Key)> in
            .success((modifiers, key))
        }
    }
}

/// A binding is a sequence attempt when it has at least two segments and the
/// first segment is not a modifier. Such bindings never fall through to chord
/// parsing: `g-cmd-w` must report the misplaced modifier, not a confusing
/// chord-modifier error, and `g--w` must not silently become `g-w`.
private func parseSequenceBindingIfPresent(
    _ binding: String,
    _ rawCommand: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ mapping: [String: Key],
    errors: inout [TomlParseError],
    result: inout [String: SequenceBinding]
) -> Bool {
    let rawKeys = binding.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
    guard rawKeys.count >= 2, modifiersMap[rawKeys[0]] == nil else { return false }
    let seqBindingResult: ParsedToml<SequenceBinding> = tryParseSequenceBinding(binding, backtrace, mapping).flatMap { path in
        parseCommandOrCommands(rawCommand).toParsedToml(backtrace).map { cmds in
            SequenceBinding(path: path, commands: cmds, descriptionWithKeyNotation: binding)
        }
    }
    guard let seqBinding = seqBindingResult.getOrNil(appendErrorTo: &errors) else { return true }
    if result.keys.contains(seqBinding.descriptionWithKeyNotation) {
        errors.append(.semantic(backtrace, "'\(seqBinding.descriptionWithKeyNotation)' Sequence binding redeclaration"))
    }
    result[seqBinding.descriptionWithKeyNotation] = seqBinding
    return true
}

private func parseChordBinding(
    _ binding: String,
    _ rawCommand: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ mapping: [String: Key],
    errors: inout [TomlParseError],
    result: inout [String: HotkeyBinding]
) {
    let parsed: ParsedToml<HotkeyBinding> = parseBinding(binding, backtrace, mapping).flatMap { modifiers, key in
        parseCommandOrCommands(rawCommand).toParsedToml(backtrace).map {
            HotkeyBinding(modifiers, key, $0, descriptionWithKeyNotation: binding)
        }
    }
    if let chord = parsed.getOrNil(appendErrorTo: &errors) {
        if result.keys.contains(chord.descriptionWithKeyCode) {
            errors.append(.semantic(backtrace, "'\(chord.descriptionWithKeyCode)' Binding redeclaration"))
        }
        result[chord.descriptionWithKeyCode] = chord
    }
}

/// A complete binding cannot also be a prefix of a longer one (`g-w` next to
/// `g-w-1`): the matcher would have to guess whether the last key runs the
/// command or opens the deeper layer. Reject the pair with a config error
/// and drop the longer binding, keeping the complete one that used to win.
/// Two notations resolving to the same key path (possible with a remapped
/// layout) are likewise a redeclaration.
private func rejectConflictingSequences(
    _ result: inout [String: SequenceBinding],
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError]
) {
    let bindings = result.values.sorted { $0.descriptionWithKeyNotation < $1.descriptionWithKeyNotation }
    var dropped: Set<String> = []
    for (index, binding) in bindings.enumerated() where !dropped.contains(binding.descriptionWithKeyNotation) {
        for other in bindings[(index + 1)...] where !dropped.contains(other.descriptionWithKeyNotation) {
            if binding.path == other.path {
                errors.append(.semantic(backtrace + .key(other.descriptionWithKeyNotation),
                    "'\(other.descriptionWithKeyNotation)' resolves to the same keys as '\(binding.descriptionWithKeyNotation)'; remove one of them"))
                dropped.insert(other.descriptionWithKeyNotation)
            } else if other.path.count > binding.path.count,
                      Array(other.path.prefix(binding.path.count)) == binding.path {
                errors.append(.semantic(backtrace + .key(other.descriptionWithKeyNotation),
                    "'\(binding.descriptionWithKeyNotation)' is a complete binding and also a prefix of '\(other.descriptionWithKeyNotation)'; a key cannot both run a command and open a deeper layer, so remove one of them"))
                dropped.insert(other.descriptionWithKeyNotation)
            } else if binding.path.count > other.path.count,
                      Array(binding.path.prefix(other.path.count)) == other.path {
                errors.append(.semantic(backtrace + .key(binding.descriptionWithKeyNotation),
                    "'\(other.descriptionWithKeyNotation)' is a complete binding and also a prefix of '\(binding.descriptionWithKeyNotation)'; a key cannot both run a command and open a deeper layer, so remove one of them"))
                dropped.insert(binding.descriptionWithKeyNotation)
                break
            }
        }
    }
    for notation in dropped { result.removeValue(forKey: notation) }
}
