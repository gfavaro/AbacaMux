import AppKit

extension Monitor {
    @MainActor
    var visibleRectPaddedByOuterGaps: Rect {
        let topLeft = visibleRect.topLeftCorner
        let gaps = ResolvedGaps(gaps: config.gaps, monitor: self)
        let leftInset = gaps.outer.left.toDouble()
        let rightInset = gaps.outer.right.toDouble()
        return Rect(
            topLeftX: topLeft.x + leftInset,
            topLeftY: topLeft.y + gaps.outer.top.toDouble(),
            width: visibleRect.width - leftInset - rightInset,
            height: visibleRect.height - gaps.outer.top.toDouble() - gaps.outer.bottom.toDouble(),
        )
    }

    @MainActor
    var monitorId_oneBased: Int? {
        sortedMonitors.firstIndex { $0.rect.topLeftCorner == rect.topLeftCorner }.map { $0 + 1 }
    }
}

/// Resolve a display by its stable UUID, case-insensitively. Nil for a
/// missing/empty UUID or a display that is no longer connected.
@MainActor
func monitor(forDisplayUUID uuid: String?) -> Monitor? {
    guard let uuid, !uuid.isEmpty else { return nil }
    return sortedMonitors.first { $0.displayUUID?.caseInsensitiveCompare(uuid) == .orderedSame }
}
