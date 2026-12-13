import AppKit
import Common

/// `winmuxx://` URL-handling for external launchers (Leader Key, Alfred,
/// Raycast, shell scripts). This is an allowlist, not a command pipe: each
/// route is rebuilt from validated parts into one fixed command shape, so
/// a crafted URL cannot reach arbitrary commands (no exec, no config edits).
/// A route must match exactly — extra path segments, a query on a route
/// that takes none, userinfo, a port or a fragment all reject the URL
/// instead of being silently ignored.
enum WinMuxURLScheme {
    static let scheme = "winmuxx"

    enum Route: Equatable {
        case command(String)
    }

    /// Maps a URL to the internal command string to run, or nil to ignore it.
    @MainActor
    static func command(for url: URL) -> String? {
        guard case .command(let command) = route(for: url) else { return nil }
        return command
    }

    /// The scheme is validated before any route: another app's
    /// `otherapp://workspace/2` is not ours to act on.
    @MainActor
    static func route(for url: URL) -> Route? {
        guard url.scheme?.lowercased() == scheme, let host = url.host?.lowercased() else { return nil }
        guard url.user == nil, url.password == nil, url.port == nil, url.fragment == nil else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // Only palette takes a query; every other route rejects one.
        if host != "palette", !query.isEmpty { return nil }
        switch host {
            case "workspace":
                guard path.count == 1, let target = path.first else { return nil }
                if target == "next" { return .command("workspace next") }
                if target == "prev" { return .command("workspace prev") }
                guard isWorkspaceTarget(target) else { return nil }
                return .command("workspace \(target)")
            case "move-window":
                guard path.count == 1, let target = path.first else { return nil }
                if target == "next" || target == "prev" {
                    return .command("move-node-to-workspace \(target)")
                }
                guard isWorkspaceTarget(target) else { return nil }
                return .command("move-node-to-workspace \(target)")
            case "mode":
                guard path.count == 1, let name = path.first, isSafeTarget(name), config.modes[name] != nil else { return nil }
                return .command("mode \(name)")
            case "focus":
                guard path.count == 1, let direction = path.first,
                      ["left", "right", "up", "down"].contains(direction) else { return nil }
                return .command("focus \(direction)")
            case "layout":
                guard path.count == 1, let layout = path.first,
                      ["dwindle", "master", "tabbed", "scrolling"].contains(layout) else { return nil }
                return .command("workspace-layout \(layout)")
            case "palette":
                guard path.isEmpty else { return nil }
                // Exact query validation, like every other route: only
                // recent=1 and/or group=1, each at most once. Anything
                // else rejects instead of being silently dropped.
                var flags: [String] = []
                for item in query {
                    guard item.value == "1" else { return nil }
                    switch item.name {
                        case "recent" where !flags.contains("--recent"): flags.append("--recent")
                        case "group" where !flags.contains("--group-by-workspace"): flags.append("--group-by-workspace")
                        default: return nil
                    }
                }
                return .command((["palette"] + flags).joined(separator: " "))
            case "open-sidebar":
                guard path.isEmpty else { return nil }
                return .command("open-sidebar")
            default:
                return nil
        }
    }

    /// A workspace/mode name that is safe to interpolate into the rebuilt
    /// command: it must not start with `-` (which the command parser would
    /// read as a flag, e.g. `--back-and-forth`) or `.` (dot segments), and
    /// may only contain name characters after that.
    /// A workspace target must also be a valid workspace name, so reserved
    /// and underscore-prefixed names (`_foo`, `focused`, ...) reject here
    /// exactly as they do in the CLI and config.
    private static func isWorkspaceTarget(_ target: String) -> Bool {
        isSafeTarget(target) && WorkspaceName.parse(target).getOrNil() != nil
    }

    private static func isSafeTarget(_ target: String) -> Bool {
        guard let first = target.unicodeScalars.first,
              CharacterSet.alphanumerics.contains(first) || first == "_" else { return false }
        return target.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || CharacterSet(charactersIn: "-._").contains($0)
        }
    }

    @MainActor
    static func handle(_ urls: [URL]) {
        for url in urls {
            switch route(for: url) {
                case .command(let commandString):
                    guard case .cmd(let command) = parseCommand(commandString),
                          let token = RunSessionGuard.isServerEnabled else { continue }
                    Task { @MainActor in
                        do {
                            let result = try await runLightSession(
                                .menuBarButton, token,
                                shouldSchedulePostRefresh: !command.canSkipPostCommandRefresh,
                            ) {
                                try await [command].runCmdSeq(.defaultEnv, .emptyStdin)
                            }
                            showShortcutFailure("winmuxx://\(url.host ?? "")", result)
                        } catch {
                            NoticePanel.shared.show(
                                title: "URL action did not run",
                                body: error.localizedDescription,
                                seconds: 2.5,
                            )
                        }
                    }
                case nil:
                    // Align with the CLI/binding paths, which report an
                    // unknown mode or bad target instead of ignoring it:
                    // a winmuxx:// URL that matches no route says so once.
                    if url.scheme?.lowercased() == scheme {
                        NoticePanel.shared.show(
                            title: "URL action did not run",
                            body: "winmuxx://\(url.host ?? "") is not a recognized AbacaMux URL action.",
                            seconds: 2.5,
                        )
                    }
                    continue
            }
        }
    }
}
