import AppKit
import Common
import SwiftUI

/// One schematic card in the setup tour preview: a workspace as geometry
/// and app icons only — the Mapa's rule, no screenshots and no window
/// titles, so no Screen Recording permission is ever involved.
struct SetupTourCard: Equatable, Identifiable {
    let name: String
    let arrangement: String
    let appBundleIds: [String]
    let isCurrent: Bool
    var id: String { name }
    var isEmpty: Bool { appBundleIds.isEmpty }
}

/// Pure card building so the preview order/content is testable: current
/// workspace first, then occupied, then empty; icons deduplicated in
/// window order, capped so a crowded space stays a schematic.
func setupTourCards(_ cards: [SetupTourCard]) -> [SetupTourCard] {
    cards.map {
        var seen: Set<String> = []
        let apps = $0.appBundleIds.filter { seen.insert($0).inserted }
        return SetupTourCard(name: $0.name, arrangement: $0.arrangement,
                             appBundleIds: Array(apps.prefix(6)), isCurrent: $0.isCurrent)
    }.sorted {
        if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
        if $0.isEmpty != $1.isEmpty { return !$0.isEmpty }
        return $0.name < $1.name
    }
}

/// The tour shows for a genuinely new user (first-run pending, not
/// dismissed) or when explicitly asked (`ctl tour`, menu). An existing
/// install that never asks never sees it.
func setupTourShouldShow(pending: Bool, dismissed: Bool, explicit: Bool) -> Bool {
    explicit || (pending && !dismissed)
}

/// Arrange is explicit-apply only: previewing changes nothing, the
/// button balances the focused workspace's tiles, and Undo is the
/// existing one-step layout undo for that same workspace.
let setupTourArrangeCommand = "balance-sizes"
let setupTourUndoCommand = "undo-layout"

@MainActor
func currentSetupTourCards() -> [SetupTourCard] {
    setupTourCards(Workspace.all.map { workspace in
        SetupTourCard(
            name: workspaceDisplayName(workspace.name),
            arrangement: workspace.arrangement.rawValue,
            appBundleIds: (workspace.allLeafWindowsRecursive + workspace.floatingWindows)
                .compactMap(\.app.rawAppBundleId),
            isCurrent: workspace === focus.workspace,
        )
    })
}

/// First-run / explicit setup tour: schematic preview of the spaces,
/// then Arrange (explicit apply), Skip, and Undo after arranging.
struct SetupTourView: View {
    @State private var visible = FirstRunOnboarding.tourShouldShow
    @State private var cards: [SetupTourCard] = []
    @State private var arranged = false
    @State private var status: String?
    @State private var permission: WindowControlPermission?

    var body: some View {
        if visible {
            VStack(alignment: .leading, spacing: SpacingToken.s) {
                Text("Welcome to AbacaMux").font(.headline)
                Text("AbacaMux tiles your windows into workspaces. The Mapa is its map of everything: press ctrl-f (or swipe three fingers bottom-to-top) to open it, type to filter, Enter to enter a space, Esc to close. It draws geometry, icons and titles only — never screen capture, so no Screen Recording permission.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Your spaces right now (schematic preview — nothing has been moved):")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: SpacingToken.s) {
                        ForEach(cards) { card in
                            VStack(alignment: .leading, spacing: SpacingToken.xxs) {
                                Text(card.name).font(.caption).bold(card.isCurrent)
                                Text(card.arrangement).font(.caption2).foregroundStyle(.secondary)
                                HStack(spacing: 2) {
                                    if card.isEmpty {
                                        Text("empty").font(.caption2).foregroundStyle(.secondary)
                                    }
                                    ForEach(card.appBundleIds, id: \.self) { bundleId in
                                        if let icon = setupTourAppIcon(bundleId) {
                                            Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                                                .accessibilityHidden(true)
                                        }
                                    }
                                }
                            }
                            .padding(SpacingToken.s)
                            .background(RoundedRectangle(cornerRadius: 8)
                                .stroke(card.isCurrent ? Color.accentColor : Color.secondary.opacity(0.4)))
                            .accessibilityElement(children: .combine)
                            .accessibilityLabel("\(card.name), \(card.arrangement), \(pluralizedCount(card.appBundleIds.count, "app"))\(card.isCurrent ? ", current" : "")")
                        }
                    }
                }
                if let permission, permission.supportsScopedGrant {
                    Text(WindowControlPermissionCopy.whyBypass)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(WindowControlPermissionCopy.whatItNeverDoes)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(permission.detail)
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(WindowControlPermissionCopy.legacy)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Your config lives at \(configUrl.path) — Settings edits that same file.")
                    .fixedSize(horizontal: false, vertical: true)
                if let status {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Arrange") { runTourCommand(setupTourArrangeCommand, arranged: true) }
                        .help("Balance the focused workspace's tiles. Nothing moves until you click this.")
                    if arranged {
                        Button("Undo") { runTourCommand(setupTourUndoCommand, arranged: false) }
                    }
                    Spacer()
                    Button("Skip") { dismiss() }
                    Button("Got it") { dismiss() }
                }
            }
            .onAppear {
                cards = currentSetupTourCards()
                permission = currentWindowControlPermission()
            }
        }
    }

    private func dismiss() {
        FirstRunOnboarding.dismissTour()
        visible = false
    }

    private func runTourCommand(_ script: String, arranged newArranged: Bool) {
        guard case .cmd(let command) = parseCommand(script),
              let token = RunSessionGuard.isServerEnabled(orIsEnableCommand: command) else {
            status = "Window management is paused; resume it to arrange."
            return
        }
        Task { @MainActor in
            await runUnattendedLightSession(.menuBarButton, token, shouldSchedulePostRefresh: true) {
                let result = try await [command].runCmdSeq(.defaultEnv, .emptyStdin)
                if result.exitCode == 0 {
                    arranged = newArranged
                    status = newArranged
                        ? "Arranged the focused workspace. Undo puts it back."
                        : "Undone."
                    cards = currentSetupTourCards()
                } else {
                    status = result.stderr.joined(separator: " ")
                }
            }
        }
    }
}

@MainActor
private func setupTourAppIcon(_ bundleId: String) -> NSImage? {
    NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId)
        .map { NSWorkspace.shared.icon(forFile: $0.path) }
}
