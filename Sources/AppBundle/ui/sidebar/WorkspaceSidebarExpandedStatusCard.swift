import Foundation
import SwiftUI

struct WorkspaceSidebarExpandedStatusCard: View {
    @SidebarColors var sidebarColors: WorkspaceSidebarPalette
    let date: Date
    let sectionWidth: CGFloat
    let showsSeconds: Bool
    let showsDate: Bool
    let showsWeekday: Bool
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar

    private var dateLines: WorkspaceSidebarExpandedClockDateLines {
        WorkspaceSidebarExpandedClockDateLines(date: date, locale: locale, calendar: calendar)
    }

    private var accessibilitySummary: String {
        workspaceSidebarExpandedClockAccessibilitySummary(
            date: date,
            showsSeconds: showsSeconds,
            showsDate: showsDate,
            showsWeekday: showsWeekday,
            locale: locale,
            calendar: calendar
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.xxs) {
            HStack(alignment: .top, spacing: SpacingToken.xs) {
                Text(date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(sidebarColors.text(opacity: 0.90))
                    .lineLimit(1)
                if showsSeconds {
                    Text(date, format: .dateTime.second(.twoDigits))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(sidebarColors.text(opacity: 0.34))
                        .lineLimit(1)
                        .padding(.top, SpacingToken.s)
                }
            }
            .layoutPriority(1)

            if showsWeekday {
                dateLine(dateLines.weekday)
            }
            if showsDate {
                dateLine(dateLines.monthAndDay)
            }
        }
        .padding(.horizontal, SpacingToken.m)
        .padding(.vertical, SpacingToken.s)
        .frame(
            width: sectionWidth,
            height: workspaceSidebarExpandedClockCardHeight(showsDate: showsDate, showsWeekday: showsWeekday),
            alignment: .leading,
        )
        .background(
            RoundedRectangle(cornerRadius: workspaceSidebarStatusCornerRadius, style: .continuous)
                .fill(sidebarColors.foreground.opacity(GlassToken.fillResting))
                .overlay {
                    RoundedRectangle(cornerRadius: workspaceSidebarStatusCornerRadius, style: .continuous)
                        .strokeBorder(sidebarColors.foreground.opacity(GlassToken.cardStroke), lineWidth: StrokeToken.hairline)
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilitySummary))
    }

    private func dateLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: TypographyToken.title, weight: .semibold))
            .foregroundStyle(sidebarColors.text(opacity: 0.48))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .allowsTightening(true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
