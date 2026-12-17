import AppKit
import Common
import Foundation

// MARK: - Exact drop ghost geometry (schematic miniature, no pixels)

/// The exact miniature geometry the dragged window will occupy if
/// dropped with `zone` on a tile: a split takes half the tile, a swap
/// the whole tile, a tab join a new segment of the tab strip. This is
/// the drop ghost — what you see is where it lands, not the intent
/// zone the pointer happens to be in.
func mapaDropGhostFrame(_ zone: WindowDropZone, in tileFrame: CGRect) -> CGRect {
    let inset: CGFloat = 2
    let frame: CGRect
    switch zone {
        case .left:
            frame = CGRect(x: tileFrame.minX, y: tileFrame.minY,
                           width: tileFrame.width / 2, height: tileFrame.height)
        case .right:
            frame = CGRect(x: tileFrame.midX, y: tileFrame.minY,
                           width: tileFrame.width / 2, height: tileFrame.height)
        case .top:
            frame = CGRect(x: tileFrame.minX, y: tileFrame.minY,
                           width: tileFrame.width, height: tileFrame.height / 2)
        case .bottom:
            frame = CGRect(x: tileFrame.minX, y: tileFrame.midY,
                           width: tileFrame.width, height: tileFrame.height / 2)
        case .middle:
            frame = tileFrame
        case .tab:
            let stripHeight = min(max(tileFrame.height * 0.18, 14), tileFrame.height / 3)
            frame = CGRect(x: tileFrame.midX, y: tileFrame.minY,
                           width: tileFrame.width / 2, height: stripHeight)
    }
    return frame.insetBy(dx: inset, dy: inset)
}

/// The insertion bar on the seam a split will create; nil for swap/tab,
/// where the ghost itself is the whole story.
func mapaDropInsertionBar(_ zone: WindowDropZone, in tileFrame: CGRect) -> CGRect? {
    let thickness: CGFloat = 3
    switch zone {
        case .left, .right:
            return CGRect(x: tileFrame.midX - thickness / 2, y: tileFrame.minY + 2,
                          width: thickness, height: max(tileFrame.height - 4, 0))
        case .top, .bottom:
            return CGRect(x: tileFrame.minX + 2, y: tileFrame.midY - thickness / 2,
                          width: max(tileFrame.width - 4, 0), height: thickness)
        case .middle, .tab:
            return nil
    }
}

/// Intent zone with hysteresis: once a zone is chosen, the pointer
/// must leave its frame expanded by `margin` before the intent flips,
/// so hovering on a zone boundary does not flicker split/swap/tab.
func mapaIntentZone(at point: CGPoint, in tileFrame: CGRect,
                    previous: WindowDropZone?, margin: CGFloat = 8) -> WindowDropZone? {
    if let previous, let previousFrame = mapaIntentZoneFrame(previous, in: tileFrame),
       previousFrame.insetBy(dx: -margin, dy: -margin).contains(point),
       tileFrame.contains(point) {
        return previous
    }
    return mapaIntentZone(at: point, in: tileFrame)
}

