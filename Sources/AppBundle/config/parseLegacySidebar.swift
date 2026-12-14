import Foundation
import TOMLKit

private let legacySidebarParser: [String: any ParserProtocol<LegacySidebarConfig>] = [
    "position": Parser(\.position) { raw, backtrace in
        parseString(raw, backtrace).flatMap { LegacySidebarPosition(rawValue: $0).orFailure(.semantic(backtrace, "Possible values: left, right")) }
    },
    "height-mode": Parser(\.heightMode) { raw, backtrace in
        parseString(raw, backtrace).flatMap { value in
            LegacySidebarHeightMode(rawValue: value).map { Optional($0) }.orFailure(.semantic(backtrace, "Possible values: standard, centered, full"))
        }
    },
    "enabled": Parser(\.enabled, parseBool),
    "enable-focus": Parser(\.enableFocus, parseBool),
    "stay-on-top": Parser(\.stayOnTop, parseBool),
    "auto-hide": Parser(\.autoHide, parseBool),
    "always-expanded": Parser(\.alwaysExpanded, parseBool),
    "collapsed-width": Parser(\.collapsedWidth, parseLegacySidebarWidth),
    "width": Parser(\.width, parseLegacySidebarWidth),
    "monitor": Parser(\.monitor) { value, backtrace, errors in
        parseMonitorDescriptions(value, backtrace, &errors)
    },
    "show-clock": Parser(\.showClock, parseBool),
    "show-seconds": Parser(\.showSeconds, parseBool),
    "show-date": Parser(\.showDate, parseBool),
    "show-weekday": Parser(\.showWeekday, parseBool),
    "menu-bar-background": Parser(\.menuBarBackground, parseBool),
    "frosted-tint": Parser(\.frostedTint, parseChromeFrostedTint),
    "chrome-style": Parser(\.chromeStyle, parseChromeStyle),
    "solid-chrome-color": Parser(\.solidChromeColor, parseChromeSolidColor),
    "solid-chrome-custom-color": Parser(\.solidChromeCustomColor, parseChromeSolidCustomColor),
    "workspace-labels": Parser(\.workspaceLabels, parseWorkspaceLabels),
]

func parseLegacySidebar(
    _ raw: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError],
) -> LegacySidebarConfig {
    var parsed = parseTable(raw, LegacySidebarConfig(), legacySidebarParser, backtrace, &errors)
    // Preserve the legacy key only when the modern setting is absent. This makes the
    // Appearance setting authoritative for configs that contain both keys.
    if let modernRawValue = raw.table?["chrome-style"]?.string,
       let modernStyle = ChromeStyle(rawValue: modernRawValue)
    {
        parsed.chromeStyle = modernStyle
    }
    if parsed.alwaysExpanded, parsed.width <= parsed.collapsedWidth {
        errors += [.semantic(
            backtrace + .key("width"),
            "Must be greater than collapsed-width when always-expanded is true",
        )]
    }
    return parsed
}

private func parseChromeSolidCustomColor(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<String> {
    parseString(raw, backtrace).flatMap { rawValue in
        normalizedChromeColorHex(rawValue).orFailure(.semantic(backtrace, "Use a six-digit hex color, such as #1A2B3C"))
    }
}

private func parseChromeFrostedTint(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<ChromeFrostedTint> {
    parseString(raw, backtrace).flatMap { value in
        ChromeFrostedTint(rawValue: value).orFailure(.semantic(
            backtrace,
            "Possible values: \(ChromeFrostedTint.allCases.map(\.rawValue).joined(separator: ", "))",
        ))
    }
}

private func parseChromeStyle(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<ChromeStyle> {
    parseString(raw, backtrace).flatMap { rawValue in
        ChromeStyle(rawValue: rawValue).orFailure(.semantic(
            backtrace,
            "Possible values: \(ChromeStyle.allCases.map(\.rawValue).joined(separator: ", "))",
        ))
    }
}

private func parseChromeSolidColor(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<ChromeSolidColor> {
    parseString(raw, backtrace).flatMap { rawValue in
        ChromeSolidColor(rawValue: rawValue).orFailure(.semantic(
            backtrace,
            "Possible values: \(ChromeSolidColor.allCases.map(\.rawValue).joined(separator: ", "))",
        ))
    }
}

private func parseLegacySidebarWidth(_ raw: TOMLValueConvertible, _ backtrace: TomlBacktrace) -> ParsedToml<Int> {
    parseInt(raw, backtrace)
        .filter(.semantic(backtrace, "Must be greater than 0")) { $0 > 0 }
}

private func parseWorkspaceLabels(
    _ raw: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError],
) -> [String: String] {
    parseLegacySidebarStringTable(raw, backtrace, &errors) { label, _, _ in label }
}

/// Parses a table of string values; `transform` may reject a value by returning nil.
private func parseLegacySidebarStringTable(
    _ raw: TOMLValueConvertible,
    _ backtrace: TomlBacktrace,
    _ errors: inout [TomlParseError],
    transform: (_ value: String, _ backtrace: TomlBacktrace, _ errors: inout [TomlParseError]) -> String?,
) -> [String: String] {
    guard let rawTable = raw.table else {
        errors += [expectedActualTypeError(expected: .table, actual: raw.type, backtrace)]
        return [:]
    }
    var result: [String: String] = [:]
    for (key, rawValue) in rawTable {
        let valueBacktrace = backtrace + .key(key)
        guard let value = parseString(rawValue, valueBacktrace).getOrNil(appendErrorTo: &errors) else { continue }
        if let transformed = transform(value, valueBacktrace, &errors) {
            result[key] = transformed
        }
    }
    return result
}

func normalizedChromeColorHex(_ raw: String) -> String? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
    let allowedCharacters = Set("0123456789abcdefABCDEF")
    guard hex.count == 6,
          hex.allSatisfy({ allowedCharacters.contains($0) })
    else {
        return nil
    }
    return "#\(hex.uppercased())"
}

