import AppKit
import SwiftUI

/// A border color from Settings text: `accent`, `#RRGGBB` or `#RRGGBBAA`, as `[borders]` accepts.
@MainActor
func settingsPreviewColor(hex: String) -> Color? {
    if hex.lowercased() == windowBorderAccentColor { return Color(nsColor: winMuxAccentColor) }
    let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
    guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
    let rgb = digits.count == 8 ? value >> 8 : value
    let alpha = digits.count == 8 ? Double(value & 255) / 255 : 1
    return Color(.sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
        blue: Double(rgb & 255) / 255, opacity: alpha)
}

/// What the border settings look like together: a focused and an unfocused window at the real
/// width, in the chosen colors and order.
struct SettingsBorderPreview: View {
    let enabled: Bool
    let width: Double
    let activeColor: String
    let inactiveColor: String
    let order: WindowBorderOrder

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            Text("Border preview").font(.headline)
            HStack(spacing: SpacingToken.l) {
                window(focused: true)
                window(focused: false)
            }
            .padding(SpacingToken.l)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
            .accessibilityHidden(true)
            SettingsDescription(settingsBorderPreviewCaption(enabled: enabled, width: width, order: order))
        }
    }

    private func window(focused: Bool) -> some View {
        let radius: CGFloat = 8
        let stroke = CGFloat(enabled ? width : 0)
        let color = settingsPreviewColor(hex: focused ? activeColor : inactiveColor) ?? .clear
        let border = RoundedRectangle(cornerRadius: radius + stroke / 2).strokeBorder(color, lineWidth: stroke)
            .padding(order == .below ? -stroke : 0)
        return ZStack {
            if order == .below { border }
            RoundedRectangle(cornerRadius: radius)
                .fill(Color(nsColor: .textBackgroundColor))
                .overlay(alignment: .topLeading) {
                    HStack(spacing: SpacingToken.xs) { ForEach(0..<3) { _ in Circle().fill(Color.secondary.opacity(0.4)).frame(width: 6, height: 6) } }
                        .padding(SpacingToken.s)
                }
                .overlay(Text(focused ? "Focused" : "Other").font(.caption).foregroundStyle(.secondary))
            if order == .above { border }
        }
        .frame(width: 150, height: 92)
    }
}

func settingsBorderPreviewCaption(enabled: Bool, width: Double, order: WindowBorderOrder) -> String {
    guard enabled, width > 0 else { return "Borders are off." }
    let points = width.rounded() == width ? String(Int(width)) : String(width)
    let placement = order == .below ? "drawn behind the window, so only the outer part shows" : "drawn over the window's edge"
    return "\(points)-point border \(placement)."
}

/// A tab group as it appears: a tab bar above its windows, the front window's tab highlighted.
struct SettingsTabGroupPreview: View {
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            Text("Tab group preview").font(.headline)
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.15)))
                    .frame(width: 200, height: 64)
                    .padding(.top, SpacingToken.xs)
                if enabled {
                    HStack(spacing: SpacingToken.xxs) {
                        ForEach(["Notes", "Mail", "Safari"], id: \.self) { title in
                            Text(title)
                                .font(.system(size: TypographyToken.caption, weight: title == "Notes" ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 18)
                                .background(RoundedRectangle(cornerRadius: 5)
                                    .fill(title == "Notes" ? Color(nsColor: winMuxAccentColor).opacity(0.25) : Color.primary.opacity(0.06)))
                        }
                    }
                    .frame(width: 200)
                }
            }
            .padding(SpacingToken.m)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .windowBackgroundColor)))
            .accessibilityHidden(true)
            SettingsDescription(enabled
                ? "Three windows in one group. The tab bar above them shows every window; the highlighted tab is in front. Click a tab to switch."
                : "Tab strips are off: a group's windows overlap with small offsets instead.")
        }
    }
}
