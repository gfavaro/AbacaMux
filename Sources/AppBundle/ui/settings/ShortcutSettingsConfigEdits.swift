import Common
import Foundation

func updateModeBindingConfig(
    in configText: String,
    modeName: String = mainModeId,
    tableKey: String = "binding",
    managedCommands: Set<String>,
    assignments: [String: String],
) -> String {
    let sectionHeader = "[mode.\(modeName).\(tableKey)]"
    let lines = configText.components(separatedBy: "\n")
    let renderedAssignments = assignments
        .sorted { $0.key < $1.key }
        .map { tomlModeBindingLine(notation: $0.key, command: $0.value) }

    guard let sectionIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == sectionHeader }) else {
        guard !renderedAssignments.isEmpty else { return configText }
        var result = configText
        if !result.isEmpty, !result.hasSuffix("\n") {
            result += "\n"
        }
        if !result.isEmpty {
            result += "\n"
        }
        result += "\(sectionHeader)\n"
        result += renderedAssignments.joined(separator: "\n")
        return result
    }

    let sectionEnd = lines[(sectionIndex + 1)...]
        .firstIndex(where: isTomlSectionHeader)
        ?? lines.endIndex

    var resultLines = Array(lines[..<sectionIndex])
    var bodyLines: [String] = []
    for line in lines[(sectionIndex + 1)..<sectionEnd] {
        if let entry = parseTomlStringAssignment(line) {
            let command = canonicalConfigCommandScript(entry.value) ?? entry.value
            if assignments.keys.contains(entry.key) || managedCommands.contains(command) {
                continue
            }
        }
        bodyLines.append(line)
    }
    bodyLines.append(contentsOf: renderedAssignments)

    if bodyLines.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
        resultLines.append(sectionHeader)
        resultLines.append(contentsOf: bodyLines)
    } else if !resultLines.isEmpty, resultLines.last?.isEmpty == false {
        resultLines.append("")
    }
    resultLines.append(contentsOf: lines[sectionEnd...])
    return resultLines.joined(separator: "\n")
}


/// Applies `assignments` (notation -> command) to one mode table, dropping
/// existing lines for those keys and for `removingNotations` regardless of
/// value shape (strings and command arrays alike) so a nerd-authored array
/// entry is never duplicated. Callers pass only the rows that changed:
/// every other line — untouched bindings included — is preserved verbatim,
/// so editing one binding never re-renders another through its display
/// text.
func updateCustomBindingConfig(
    in configText: String,
    modeName: String = mainModeId,
    tableKey: String,
    assignments: [String: String],
    removingNotations: Set<String> = [],
) -> String {
    let dropNotations = removingNotations.union(assignments.keys)
    let sectionHeader = "[mode.\(modeName).\(tableKey)]"
    let lines = configText.components(separatedBy: "\n")
    let renderedAssignments = assignments
        .sorted { $0.key < $1.key }
        .map { tomlModeBindingLine(notation: $0.key, command: $0.value) }

    guard let sectionIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == sectionHeader }) else {
        guard !renderedAssignments.isEmpty else { return configText }
        var result = configText
        if !result.isEmpty, !result.hasSuffix("\n") {
            result += "\n"
        }
        if !result.isEmpty {
            result += "\n"
        }
        result += "\(sectionHeader)\n"
        result += renderedAssignments.joined(separator: "\n")
        return result
    }

    let sectionEnd = lines[(sectionIndex + 1)...]
        .firstIndex(where: isTomlSectionHeader)
        ?? lines.endIndex

    var resultLines = Array(lines[..<sectionIndex])
    var bodyLines: [String] = []
    for line in lines[(sectionIndex + 1)..<sectionEnd] {
        if let key = tomlLineKey(line), dropNotations.contains(key) {
            continue
        }
        bodyLines.append(line)
    }
    bodyLines.append(contentsOf: renderedAssignments)

    if bodyLines.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
        resultLines.append(sectionHeader)
        resultLines.append(contentsOf: bodyLines)
    } else if !resultLines.isEmpty, resultLines.last?.isEmpty == false {
        resultLines.append("")
    }
    resultLines.append(contentsOf: lines[sectionEnd...])
    return resultLines.joined(separator: "\n")
}

private func tomlLineKey(_ line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let equals = trimmed.firstIndex(of: "=") else { return nil }
    let rawKey = String(trimmed[..<equals]).trimmingCharacters(in: .whitespaces)
    return parseTomlKey(rawKey)
}

func canonicalConfigCommandScript(_ raw: String) -> String? {
    switch parseCommand(raw) {
        case .cmd(let command):
            command.args.description
        case .help, .failure:
            nil
    }
}

/// Splits a `; `-chained command script into its commands. A `; ` inside
/// single or double quotes is argument text, not a chain separator, so
/// `exec-and-forget echo 'a; b'` stays one command. An unquoted `; ` is
/// always a separator: the display form cannot distinguish a chain after
/// `exec-and-forget` from shell syntax inside its script.
func splitConfigCommandScript(_ script: String) -> [String] {
    var segments: [String] = []
    var current = ""
    var quote: Character?
    var escaped = false
    let chars = Array(script)
    var index = 0
    while index < chars.count {
        let char = chars[index]
        if escaped {
            current.append(char)
            escaped = false
        } else if let activeQuote = quote {
            current.append(char)
            if char == "\\" {
                escaped = true
            } else if char == activeQuote {
                quote = nil
            }
        } else if char == "'" || char == "\"" {
            quote = char
            current.append(char)
        } else if char == ";", index + 1 < chars.count, chars[index + 1] == " " {
            segments.append(current)
            current = ""
            index += 1 // also consume the space
        } else {
            current.append(char)
        }
        index += 1
    }
    segments.append(current)
    return segments
}

/// Whether every command in a `; `-chained script parses on its own.
func configCommandScriptParses(_ script: String) -> Bool {
    let segments = splitConfigCommandScript(script)
    return !segments.isEmpty && segments.allSatisfy { canonicalConfigCommandScript($0) != nil }
}



private struct TomlStringAssignment {
    let key: String
    let value: String
}

private func parseTomlStringAssignment(_ line: String) -> TomlStringAssignment? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), let equals = trimmed.firstIndex(of: "=") else { return nil }
    let rawKey = String(trimmed[..<equals]).trimmingCharacters(in: .whitespaces)
    let rawValue = stripTomlInlineComment(String(trimmed[trimmed.index(after: equals)...]))
        .trimmingCharacters(in: .whitespaces)
    guard let key = parseTomlKey(rawKey), let value = parseTomlStringLiteral(rawValue) else { return nil }
    return TomlStringAssignment(key: key, value: value)
}

private func stripTomlInlineComment(_ raw: String) -> String {
    var result = ""
    var inSingle = false
    var inDouble = false
    var escaped = false
    for char in raw {
        if escaped {
            result.append(char)
            escaped = false
            continue
        }
        if inDouble, char == "\\" {
            result.append(char)
            escaped = true
            continue
        }
        if char == "\"" && !inSingle {
            inDouble.toggle()
        } else if char == "'" && !inDouble {
            inSingle.toggle()
        } else if char == "#", !inSingle, !inDouble {
            break
        }
        result.append(char)
    }
    return result
}

private func parseTomlKey(_ rawKey: String) -> String? {
    if let key = parseTomlStringLiteral(rawKey) {
        return key
    }
    guard !rawKey.isEmpty else { return nil }
    return rawKey
}

private func parseTomlStringLiteral(_ rawValue: String) -> String? {
    guard rawValue.count >= 2 else { return nil }
    if rawValue.first == "'", rawValue.last == "'" {
        return String(rawValue.dropFirst().dropLast())
    }
    guard rawValue.first == "\"", rawValue.last == "\"" else { return nil }
    let inner = rawValue.dropFirst().dropLast()
    var result = ""
    var escaped = false
    for char in inner {
        if escaped {
            switch char {
                case "\\":
                    result.append("\\")
                case "\"":
                    result.append("\"")
                case "n":
                    result.append("\n")
                case "r":
                    result.append("\r")
                case "t":
                    result.append("\t")
                default:
                    result.append(char)
            }
            escaped = false
            continue
        }
        if char == "\\" {
            escaped = true
        } else {
            result.append(char)
        }
    }
    return escaped ? nil : result
}

private func tomlModeBindingLine(notation: String, command: String) -> String {
    // A "; "-joined command list (the pretty rendering of a TOML array)
    // round-trips back to an array when every segment parses on its own.
    // The split is quote-aware, so a quoted "; " stays inside its command.
    let segments = splitConfigCommandScript(command)
    if segments.count > 1, segments.allSatisfy({ canonicalConfigCommandScript($0) != nil }) {
        let array = segments.map { "\"\(tomlDoubleQuoteEscape($0))\"" }.joined(separator: ", ")
        return "\(renderTomlKey(notation)) = [\(array)]"
    }
    return "\(renderTomlKey(notation)) = \"\(tomlDoubleQuoteEscape(command))\""
}

private func renderTomlKey(_ raw: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
    return raw.unicodeScalars.allSatisfy { allowed.contains($0) }
        ? raw
        : "\"\(tomlDoubleQuoteEscape(raw))\""
}

private func tomlDoubleQuoteEscape(_ raw: String) -> String {
    raw
        .replacingOccurrences(of: "\\", with: "\\\\")
        .replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n")
        .replacingOccurrences(of: "\r", with: "\\r")
        .replacingOccurrences(of: "\t", with: "\\t")
}

private func isTomlSectionHeader(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return (trimmed.hasPrefix("[[") && trimmed.hasSuffix("]]")) ||
        (trimmed.hasPrefix("[") && trimmed.hasSuffix("]"))
}
