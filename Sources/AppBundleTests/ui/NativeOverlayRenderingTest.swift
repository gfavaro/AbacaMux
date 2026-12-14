@testable import AppBundle
import AppKit
import SwiftUI
import XCTest

/// Only synthetic offscreen controls are rendered; no desktop capture or real windows are queried.
@MainActor
final class NativeOverlayRenderingTest: WorkspaceTestCase {
    func testMapaSearchAndCardsRenderInLightDarkAndIncreasedContrast() async throws {
        let model = MapaModel()
        model.monitors = [MapaMonitorInfo(key: "0,0", name: "Main",
            frame: CGRect(x: 0, y: 0, width: 1200, height: 800), isMain: true)]
        model.cards = ["Research", "Development"].enumerated().map { index, name in
            MapaWorkspaceCard(id: "\(index + 1)", displayName: name, monitorName: "",
                monitorKey: "0,0", isFocused: index == 0, isVisible: index == 0,
                tiles: (1...4).map { tile in
                    MapaWindowTile(id: UInt32(index * 4 + tile),
                        title: "Window \(index * 4 + tile) — A long document name to verify truncation",
                        appName: "Test App", icon: nil, unitFrame: nil,
                        isFocused: false, isFloating: false, isMinimized: false, tabCount: 1)
                })
        }
        for (name, scheme, contrast) in [("light", ColorScheme.light, ColorSchemeContrast.standard),
                                         ("dark", .dark, .standard), ("contrast", .light, .increased)] {
            let host = NSHostingView(rootView: MapaView(model: model, onActivate: {}, onDismiss: {}, onRename: { _, _ in })
                .environment(\.colorScheme, scheme)
                .environment(\.chromePreviewAccessibility,
                    ChromePreviewAccessibility(reduceTransparency: true, increasedContrast: contrast == .increased)))
            let size = CGSize(width: 1200, height: 800)
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: contrast == .increased ? .accessibilityHighContrastAqua : (scheme == .dark ? .darkAqua : .aqua))
            window.contentView = host
            host.frame = CGRect(origin: .zero, size: size)
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.orderFront(nil)
            defer { window.contentView = nil; window.close() }
            let laidOut = expectation(description: "Native overlay layout")
            DispatchQueue.main.async { host.layoutSubtreeIfNeeded(); laidOut.fulfill() }
            await fulfillment(of: [laidOut], timeout: 2)
            let field = try XCTUnwrap(findSearchField(host))
            XCTAssertEqual(field.placeholderString, "Search workspaces and windows…")
            let fieldRect = host.convert(field.bounds, from: field)
            XCTAssertGreaterThan(fieldRect.width, 200)
            XCTAssertTrue(host.bounds.contains(fieldRect))
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            let pixel = try XCTUnwrap(bitmap.colorAt(x: bitmap.pixelsWide - 50, y: bitmap.pixelsHigh - 50)?.usingColorSpace(.sRGB))
            // Compare through the same AppKit bitmap color profile, not raw sRGB numbers.
            let reference = NSHostingView(rootView: Color(nsColor: chromeOpaqueColor(dark: scheme == .dark)))
            reference.frame = host.bounds
            window.contentView = reference
            reference.layoutSubtreeIfNeeded()
            let referenceBitmap = try XCTUnwrap(reference.bitmapImageRepForCachingDisplay(in: reference.bounds))
            reference.cacheDisplay(in: reference.bounds, to: referenceBitmap)
            let expected = try XCTUnwrap(referenceBitmap.colorAt(x: referenceBitmap.pixelsWide / 2,
                y: referenceBitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB))
            window.contentView = host
            XCTAssertEqual(pixel.redComponent, expected.redComponent, accuracy: 2.0 / 255)
            XCTAssertEqual(pixel.greenComponent, expected.greenComponent, accuracy: 2.0 / 255)
            XCTAssertEqual(pixel.blueComponent, expected.blueComponent, accuracy: 2.0 / 255)
            let directory = projectRoot.appending(path: ".build/native-overlay-fixtures")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: directory.appending(path: "mapa-\(name).png"))
        }
    }

    private func findSearchField(_ view: NSView) -> NSSearchField? {
        if let field = view as? NSSearchField { return field }
        return view.subviews.lazy.compactMap { self.findSearchField($0) }.first
    }
}
