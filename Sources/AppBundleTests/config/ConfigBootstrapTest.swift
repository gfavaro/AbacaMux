@testable import AppBundle
import Common
import Foundation
import XCTest

@MainActor
final class ConfigBootstrapTest: XCTestCase {
    func testBootstrapPreservesExistingUserConfig() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appending(path: "winmux.toml")
        let legacy = directory.appending(path: "legacy.toml")
        let original = Data("# user configuration\nconfig-version = 2\n".utf8)
        try original.write(to: target)
        try Data("# replacement".utf8).write(to: legacy)
        XCTAssertNil(try materializeBootstrapConfigIfNeeded(
            targetUrl: target, existingLegacyUrls: [legacy], aerospaceImportUrl: legacy
        ), "existing config: no bootstrap, no first-run guidance")
        XCTAssertEqual(try Data(contentsOf: target), original)
    }

    func testBootstrapPreservesDanglingSymlinkAndCreatesItsTarget() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "WinMuxBootstrap-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appending(path: "dotfiles/winmux.toml")
        let link = directory.appending(path: "winmux.toml")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertEqual(try materializeBootstrapConfigIfNeeded(targetUrl: link, existingLegacyUrls: []), .starter)

        let attributes = try FileManager.default.attributesOfItem(atPath: link.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType, .typeSymbolicLink)
        XCTAssertEqual(try String(contentsOf: target, encoding: .utf8), starterConfigText())
    }

    func testStarterConfigParses() {
        let (parsedConfig, errors) = parseConfig(starterConfigText())
        assertEquals(errors, [])

        let bindings: [(String, String)] = parsedConfig.modes["main"]?.bindings.values.map {
            ($0.descriptionWithKeyNotation, $0.commands.prettyDescription)
        } ?? []
        let bindingMap: [String: String] = Dictionary(uniqueKeysWithValues: bindings)

        XCTAssertEqual(bindingMap["alt-slash"], "layout horizontal vertical")
        XCTAssertNil(bindingMap["alt-space"])
        XCTAssertEqual(bindingMap["alt-q"], "close")
        XCTAssertEqual(bindingMap["alt-r"], "retile")
        XCTAssertNil(bindingMap["ctrl-w"])
        XCTAssertEqual(bindingMap["ctrl-f"], "open-sidebar")
        XCTAssertEqual(bindingMap["alt-h"], "focus left")
        XCTAssertEqual(bindingMap["alt-1"], "focus --tab-index 1")
        XCTAssertEqual(bindingMap["alt-0"], "focus --tab-index 10")
        XCTAssertEqual(bindingMap["alt-tab"], "focus tab-next")
        XCTAssertEqual(bindingMap["alt-shift-tab"], "focus tab-prev")
        XCTAssertEqual(bindingMap["alt-n"], "focus dfs-next")
        XCTAssertEqual(bindingMap["alt-shift-h"], "move left")
        XCTAssertEqual(bindingMap["cmd-shift-h"], "join-with left")
        XCTAssertEqual(bindingMap["ctrl-cmd-shift-h"], "stack-with left")
        XCTAssertEqual(bindingMap["alt-cmd-j"], "swap down")
        XCTAssertEqual(bindingMap["alt-cmd-k"], "swap up")
        XCTAssertEqual(bindingMap["cmd-shift-i"], "balance-sizes")
        XCTAssertEqual(bindingMap["ctrl-1"], "workspace 1")
        XCTAssertEqual(bindingMap["ctrl-0"], "workspace 10")
        XCTAssertNil(bindingMap["ctrl-t"])  // 11-15 moved to summon keys; ctrl-t no longer defaults
        XCTAssertEqual(bindingMap["ctrl-h"], "workspace prev")
        XCTAssertEqual(bindingMap["cmd-ctrl-h"], "workspace prev")
        XCTAssertEqual(bindingMap["alt-shift-1"], "move-node-to-workspace 1")
        XCTAssertEqual(bindingMap["ctrl-shift-0"], "move-node-to-workspace 10")
        XCTAssertEqual(bindingMap["ctrl-shift-h"], "move-node-to-workspace --focus-follows-window prev")
        XCTAssertEqual(bindingMap["alt-shift-t"], "layout floating tiling")
        XCTAssertEqual(bindingMap["alt-shift-m"], "fullscreen")
        XCTAssertEqual(bindingMap["alt-slash"], "layout horizontal vertical")
        XCTAssertNil(bindingMap["alt-comma"])
        XCTAssertTrue(parsedConfig.windowTabs.enabled)
        XCTAssertEqual(parsedConfig.windowTabs.height, 36)
        XCTAssertFalse(parsedConfig.legacySidebar.enabled) // Mapa-first: sidebar surface retired
        XCTAssertEqual(parsedConfig.legacySidebar.width, 280)
        XCTAssertTrue(parsedConfig.autoReloadConfig)
        if case .constant(let horizontalGap) = parsedConfig.gaps.inner.horizontal {
            XCTAssertEqual(horizontalGap, 8)
        } else {
            XCTFail("Expected constant horizontal gap")
        }
        if case .constant(let verticalGap) = parsedConfig.gaps.inner.vertical {
            XCTAssertEqual(verticalGap, 8)
        } else {
            XCTFail("Expected constant vertical gap")
        }
        if case .constant(let outerLeftGap) = parsedConfig.gaps.outer.left {
            XCTAssertEqual(outerLeftGap, 12)
        } else {
            XCTFail("Expected constant outer left gap")
        }
        XCTAssertEqual(parsedConfig.configVersion, 2)
    }

    /// Single source of truth for defaults: the starter/reference config
    /// must parse to the same values as a minimal config, so removing any
    /// key restores the starter value. A new starter key fails here until
    /// the struct default in Config.swift matches it, or the key is added
    /// to the allowlist below with a reason.
    func testStarterConfigMatchesCanonicalDefaults() {
        let (starter, starterErrors) = parseConfig(starterConfigText())
        assertEquals(starterErrors, [])
        let (minimal, minimalErrors) = parseConfig("config-version = 2\npersistent-workspaces = []")
        assertEquals(minimalErrors, [])

        // Allowlist: starter-only content that is deliberately not a
        // struct default. Assert the seed itself so it cannot drift
        // silently, then normalize it away for the comparison.
        XCTAssertFalse(starter.modes.isEmpty, "starter seeds [mode.main.binding] shortcuts")
        XCTAssertTrue(minimal.modes.isEmpty)
        XCTAssertEqual(
            starter.onFocusedMonitorChanged.map { $0.args.description },
            ["move-mouse monitor-lazy-center"],
            "starter seeds the mouse warp; an omitted key stays empty",
        )
        XCTAssertTrue(minimal.onFocusedMonitorChanged.isEmpty)
        // config-version = 2 is in both texts above (the struct default is
        // 1 for legacy files); fullscreen-width = 1.0 in the starter matches
        // the value parsing fills in for the nil struct sentinel.

        var normalizedStarter = starter
        normalizedStarter.modes = minimal.modes
        normalizedStarter.onFocusedMonitorChanged = minimal.onFocusedMonitorChanged

        // Equatable sub-structs.
        XCTAssertEqual(normalizedStarter.legacySidebar, minimal.legacySidebar)
        XCTAssertEqual(normalizedStarter.gaps, minimal.gaps)
        XCTAssertEqual(normalizedStarter.workspaceSwipe, minimal.workspaceSwipe)
        XCTAssertEqual(normalizedStarter.windowBorders, minimal.windowBorders)
        XCTAssertEqual(normalizedStarter.menuBar, minimal.menuBar)
        XCTAssertEqual(normalizedStarter.windowTabs, minimal.windowTabs)
        XCTAssertEqual(normalizedStarter.master, minimal.master)
        XCTAssertEqual(normalizedStarter.scrolling, minimal.scrolling)
        XCTAssertEqual(normalizedStarter.modifierSides, minimal.modifierSides)
        XCTAssertEqual(normalizedStarter.keyMapping, minimal.keyMapping)
        XCTAssertEqual(normalizedStarter.execConfig, minimal.execConfig)
        XCTAssertEqual(normalizedStarter.animations, minimal.animations)

        // Scalar and collection fields (Config itself is not Equatable).
        XCTAssertEqual(normalizedStarter.appearance, minimal.appearance)
        XCTAssertEqual(normalizedStarter.accentColor, minimal.accentColor)
        XCTAssertEqual(normalizedStarter.configVersion, minimal.configVersion)
        XCTAssertEqual(normalizedStarter.enableNormalizationFlattenContainers, minimal.enableNormalizationFlattenContainers)
        XCTAssertEqual(normalizedStarter.enableNormalizationOppositeOrientationForNestedContainers, minimal.enableNormalizationOppositeOrientationForNestedContainers)
        XCTAssertEqual(normalizedStarter.defaultRootContainerLayout, minimal.defaultRootContainerLayout)
        XCTAssertEqual(normalizedStarter.defaultWorkspaceScrolling, minimal.defaultWorkspaceScrolling)
        XCTAssertEqual(normalizedStarter.defaultRootContainerOrientation, minimal.defaultRootContainerOrientation)
        XCTAssertEqual(normalizedStarter.startWorkspacesOnMainMonitor, minimal.startWorkspacesOnMainMonitor)
        XCTAssertEqual(normalizedStarter.startAtLogin, minimal.startAtLogin)
        XCTAssertEqual(normalizedStarter.noopBeep, minimal.noopBeep)
        XCTAssertEqual(normalizedStarter.autoReloadConfig, minimal.autoReloadConfig)
        XCTAssertEqual(normalizedStarter.automaticallyUnhideMacosHiddenApps, minimal.automaticallyUnhideMacosHiddenApps)
        XCTAssertEqual(normalizedStarter.automaticallyTileNewWindows, minimal.automaticallyTileNewWindows)
        XCTAssertEqual(normalizedStarter.enableShakeToToggleTiling, minimal.enableShakeToToggleTiling)
        XCTAssertEqual(normalizedStarter.windowActionsHold, minimal.windowActionsHold)
        XCTAssertEqual(normalizedStarter.windowActionsDelayMs, minimal.windowActionsDelayMs)
        XCTAssertEqual(normalizedStarter.scratchpadEnabled, minimal.scratchpadEnabled)
        XCTAssertEqual(normalizedStarter.focusFollowsMouse, minimal.focusFollowsMouse)
        XCTAssertEqual(normalizedStarter.persistentWorkspaces, minimal.persistentWorkspaces)
        XCTAssertEqual(normalizedStarter.execOnWorkspaceChange, minimal.execOnWorkspaceChange)
        XCTAssertEqual(normalizedStarter.autoAddNewWindowsToTabGroup, minimal.autoAddNewWindowsToTabGroup)
        XCTAssertEqual(normalizedStarter.fullscreenHeight, minimal.fullscreenHeight)
        XCTAssertEqual(normalizedStarter.fullscreenWidth, minimal.fullscreenWidth)
        XCTAssertEqual(normalizedStarter.singleWindowAspectRatio, minimal.singleWindowAspectRatio)
        XCTAssertEqual(normalizedStarter.followAppActivation.enabled, minimal.followAppActivation.enabled)
        XCTAssertEqual(normalizedStarter.followAppActivation.excludeApps, minimal.followAppActivation.excludeApps)
        for (starterCommands, minimalCommands) in [
            (normalizedStarter.afterStartupCommand, minimal.afterStartupCommand),
            (normalizedStarter.onFocusChanged, minimal.onFocusChanged),
            (normalizedStarter.onDisplayChanged, minimal.onDisplayChanged),
            (normalizedStarter.onModeChanged, minimal.onModeChanged),
        ] {
            XCTAssertEqual(starterCommands.map { $0.args.description }, minimalCommands.map { $0.args.description })
        }
        XCTAssertEqual(normalizedStarter.displayWindowSettings.count, minimal.displayWindowSettings.count)
        XCTAssertEqual(Set(normalizedStarter.workspaceLayouts.keys), Set(minimal.workspaceLayouts.keys))
        XCTAssertEqual(
            Set(normalizedStarter.workspaceToMonitorForceAssignment.keys),
            Set(minimal.workspaceToMonitorForceAssignment.keys),
        )
        XCTAssertEqual(normalizedStarter.onWindowDetected.count, minimal.onWindowDetected.count)

        // Pin the canonical values themselves, so changing starter and
        // struct together is a deliberate, reviewed default change.
        XCTAssertTrue(minimal.autoReloadConfig)
        XCTAssertTrue(minimal.autoAddNewWindowsToTabGroup)
        XCTAssertEqual(minimal.gaps, .default)
        XCTAssertEqual(minimal.gaps.inner.horizontal, .constant(8))
        XCTAssertEqual(minimal.gaps.inner.vertical, .constant(8))
        XCTAssertEqual(minimal.gaps.outer.left, .constant(12))
        XCTAssertEqual(minimal.gaps.outer.bottom, .constant(12))
        XCTAssertEqual(minimal.gaps.outer.top, .constant(12))
        XCTAssertEqual(minimal.gaps.outer.right, .constant(12))
        XCTAssertFalse(minimal.legacySidebar.enabled) // Mapa-first: sidebar surface retired
        XCTAssertEqual(minimal.mapa, MapaConfig())
        XCTAssertEqual(minimal.legacySidebar.collapsedWidth, 50)
        XCTAssertEqual(minimal.legacySidebar.width, 280)
        XCTAssertFalse(minimal.legacySidebar.showClock)
        XCTAssertFalse(minimal.legacySidebar.showDate)
        XCTAssertEqual(minimal.legacySidebar.heightMode, .standard)
        XCTAssertTrue(minimal.workspaceSwipe.enabled)
    }

    /// Partial tables fall back per key, not to zero/off: a lone
    /// `[gaps] inner.horizontal` keeps the other canonical gaps.
    func testPartialGapsTableKeepsCanonicalDefaultsForOmittedSides() {
        let (parsed, errors) = parseConfig("[gaps]\ninner.horizontal = 4\n")
        assertEquals(errors, [])
        XCTAssertEqual(parsed.gaps.inner.horizontal, .constant(4))
        XCTAssertEqual(parsed.gaps.inner.vertical, .constant(8))
        XCTAssertEqual(parsed.gaps.outer.left, .constant(12))
        XCTAssertEqual(parsed.gaps.outer.right, .constant(12))
    }

    func testEnsureBootstrapConfigCopiesLegacyConfig() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "WinMuxTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacyUrl = tempDir.appending(path: "legacy.toml")
        let targetUrl = tempDir.appending(path: "winmux.toml")
        let legacyText = """
            config-version = 2

            [mode.main.binding]
            alt-h = 'focus left'
            """
        try legacyText.write(to: legacyUrl, atomically: true, encoding: .utf8)

        let didMaterialize = try materializeBootstrapConfigIfNeeded(
            targetUrl: targetUrl,
            existingLegacyUrls: [legacyUrl],
        )

        XCTAssertEqual(didMaterialize, .importedLegacy)
        let copiedText = try String(contentsOf: targetUrl, encoding: .utf8)
        XCTAssertEqual(copiedText, legacyText)
    }

    func testEnsureBootstrapConfigPrefersFirstLegacyConfigWithoutFailing() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "WinMuxTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let preferredLegacyUrl = tempDir.appending(path: "preferred.toml")
        let secondaryLegacyUrl = tempDir.appending(path: "secondary.toml")
        let targetUrl = tempDir.appending(path: "winmux.toml")
        let preferredText = """
            config-version = 2

            [mode.main.binding]
            alt-h = 'focus left'
            """
        let secondaryText = """
            config-version = 2

            [mode.main.binding]
            alt-l = 'focus right'
            """
        try preferredText.write(to: preferredLegacyUrl, atomically: true, encoding: .utf8)
        try secondaryText.write(to: secondaryLegacyUrl, atomically: true, encoding: .utf8)

        let didMaterialize = try materializeBootstrapConfigIfNeeded(
            targetUrl: targetUrl,
            existingLegacyUrls: [preferredLegacyUrl, secondaryLegacyUrl],
        )

        XCTAssertEqual(didMaterialize, .importedLegacy)
        let copiedText = try String(contentsOf: targetUrl, encoding: .utf8)
        XCTAssertEqual(copiedText, preferredText)
    }

    func testEnsureBootstrapConfigImportsAerospaceConfigWhenNoWinMuxConfigExists() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appending(path: "WinMuxTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let aerospaceUrl = tempDir.appending(path: "aerospace.toml")
        let targetUrl = tempDir.appending(path: "winmux.toml")
        let aerospaceText = """
            start-at-login = false
            default-root-container-layout = 'accordion'
            accordion-padding = 22
            window-tabs.enabled = false
            exec-on-workspace-change = ['/bin/sh', '-c', 'echo $AEROSPACE_FOCUSED_WORKSPACE $AEROSPACE_PREV_WORKSPACE $AEROSPACE_WORKSPACE']

            [workspace-sidebar]
            enabled = false

            [mode.main.binding]
            alt-h = 'layout accordion tiles'
            alt-j = 'layout h_accordion v_accordion'
            alt-l = 'exec-and-forget echo $AEROSPACE_WINDOW_ID'
            """
        try aerospaceText.write(to: aerospaceUrl, atomically: true, encoding: .utf8)

        let didMaterialize = try materializeBootstrapConfigIfNeeded(
            targetUrl: targetUrl,
            existingLegacyUrls: [],
            aerospaceImportUrl: aerospaceUrl,
        )

        XCTAssertEqual(didMaterialize, .importedAeroSpace)
        let migratedText = try String(contentsOf: targetUrl, encoding: .utf8)
        XCTAssertTrue(migratedText.contains("# Migrated from AeroSpace config by WinMux."))
        XCTAssertTrue(migratedText.contains("default-root-container-layout = 'dwindle'"))
        XCTAssertFalse(migratedText.contains("tab-group-padding"))
        XCTAssertTrue(migratedText.contains("window-tabs.enabled = true"))
        XCTAssertTrue(migratedText.contains("[workspace-sidebar]"))
        XCTAssertTrue(migratedText.contains("enabled = true"))
        XCTAssertTrue(migratedText.contains("layout tab-group tiles"))
        XCTAssertTrue(migratedText.contains("layout h_tab_group v_tab_group"))
        XCTAssertTrue(migratedText.contains("$WINMUX_WINDOW_ID"))
        XCTAssertFalse(migratedText.contains("exec-on-workspace-change"))
        let activeLines = migratedText.split(separator: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
        XCTAssertFalse(activeLines.contains("accordion"))
        XCTAssertFalse(migratedText.contains("AEROSPACE_"))

        let (parsedConfig, errors) = parseConfig(migratedText)
        XCTAssertEqual(errors.descriptions, [])
        XCTAssertFalse(parsedConfig.legacySidebar.enabled) // Mapa-first: sidebar surface retired
        XCTAssertTrue(parsedConfig.windowTabs.enabled)
        XCTAssertEqual(parsedConfig.configVersion, 2)
        XCTAssertEqual(parsedConfig.modes[mainModeId]?.bindings.values.map(\.descriptionWithKeyNotation).sorted(), ["alt-h", "alt-j", "alt-l"])
    }
}
