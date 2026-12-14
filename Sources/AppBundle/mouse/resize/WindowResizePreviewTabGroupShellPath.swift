import AppKit
import Common

/// The tab group's outline in the resize preview: a single rounded rect, top
/// corners at the window's radius and bottom corners concentric with the
/// window's, matching the accent border. The bar is transparent, so there
/// is no shell fill to draw — only the mock pills inside the header.
func windowResizePreviewTabGroupShellPath(in bounds: CGRect, headerHeight: CGFloat) -> CGPath {
    let path = CGMutablePath()
    guard bounds.width > 0, bounds.height > 0 else { return path }

    let shellInset = min(windowTabGroupShellHorizontalInset(), bounds.width / 2)
    let bottomInset = min(windowTabGroupShellBottomInset(), bounds.height)
    let tabHeight = min(max(headerHeight, 0), bounds.height)
    let contentHeight = max(bounds.height - tabHeight - bottomInset, 0)
    let innerWidth = max(bounds.width - shellInset * 2, 0)
    let appRadius = min(max(min(innerWidth, contentHeight) * 0.04, 8), 22)
    let bottomOuterRadius = appRadius + shellInset

    path.addPath(windowResizePreviewRoundedRectPath(
        in: bounds,
        radii: ResizePreviewCornerRadii(
            topLeft: appRadius,
            topRight: appRadius,
            bottomRight: bottomOuterRadius,
            bottomLeft: bottomOuterRadius,
        )
    ))
    return path
}
