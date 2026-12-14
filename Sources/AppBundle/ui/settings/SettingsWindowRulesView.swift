import AppKit
import Common
import SwiftUI
import TOMLKit
import UniformTypeIdentifiers

struct SettingsRuleRow: Identifiable, Equatable {
    let id: Int
    let matches: String
    let actions: String

    init(id: Int, block: String) {
        self.id = id
        if let draft = try? SettingsRuleDraft(block: block) {
            var parts = [draft.appId, draft.appIdRegex, draft.appRegex, draft.titleRegex].filter { !$0.isEmpty }
            if !draft.workspace.isEmpty { parts.append("Workspace " + draft.workspace) }
            if draft.timing != "any" { parts.append(draft.timing.capitalized) }
            if draft.appWindows == "first" { parts.append("First window") }
            if draft.appWindows == "additional" { parts.append("Additional windows") }
            matches = parts.isEmpty ? "Any window" : parts.joined(separator: " · ")
        } else { matches = "Custom rule" }
        let row = (try? TOMLTable(string: block))?["on-window-detected"]?.array?.first?.table
        let commands = row?["run"]?.string.map { [$0] } ?? row?["run"]?.array?.compactMap(\.string) ?? []
        var declarative: [String] = []
        if row?["ignore"]?.bool == true { declarative.append("ignore") }
        if let route = row?["workspace"]?.string { declarative.append("workspace \(route)") }
        if row?["float"]?.bool == true { declarative.append("float") }
        if row?["float"]?.bool == false { declarative.append("tile") }
        if row?["sticky"]?.bool == true { declarative.append("sticky") }
        let all = declarative + commands
        actions = all.isEmpty ? "No actions" : all.joined(separator: " → ")
    }
}

enum SettingsRulesLayout {
    static func usesSplit(width: CGFloat) -> Bool { width >= 720 }
}

struct GuidedRuleActions: Equatable {
    var layout = ""
    var workspace = ""

    init?(commands: [String]) {
        for raw in commands {
            guard let command = parseCommand(raw).cmdOrNil,
                  let words = try? raw.splitArgs().get() else { return nil }
            if command is LayoutCommand, words.count == 2,
               ["floating", "tiling"].contains(words[1]), layout.isEmpty, workspace.isEmpty {
                layout = words[1]
            } else if let move = command as? MoveNodeToWorkspaceCommand, words.count == 2,
                      case .direct = move.args.target.val, workspace.isEmpty {
                workspace = words[1]
            } else { return nil }
        }
    }

    var rendered: String {
        var commands: [String] = []
        if !layout.isEmpty { commands.append("layout \(layout)") }
        if !workspace.isEmpty { commands.append("move-node-to-workspace " + settingsQuotedString(workspace)) }
        return "[" + commands.map(settingsQuotedString).joined(separator: ", ") + "]"
    }
}

/// Whether creating a rule that moves windows to a workspace must ask first.
/// Mirrors `placementRuleWarnings`: a positive numeric target is a display
/// position even when listed in `persistent-workspaces`, an unlisted named
/// target is dynamic, and an invalid name can neither be pinned (it would
/// break config reload) nor saved as a move target. A custom rule has no
/// guided workspace, so it decides `.none` here; new rules in this form are
/// always guided, so every placement target the user can set is covered, and
/// custom actions stay with the configuration editor.
enum SettingsRulePinDecision: Equatable {
    case none
    case pinNamed(String)
    case numericPositional(Int)
    case invalidName(String)

    static func decide(workspace: String?, persistentNames: [String]) -> Self {
        guard let workspace, !workspace.isEmpty else { return .none }
        if let index = parsePositiveWorkspaceDisplayIndex(workspace) { return .numericPositional(index) }
        guard WorkspaceName.parse(workspace).getOrNil() != nil else { return .invalidName(workspace) }
        return persistentNames.contains(workspace) ? .none : .pinNamed(workspace)
    }

    /// Inline warning under the guided workspace field, so editing an existing
    /// rule (which autosaves and must never prompt) still says what is wrong.
    var hint: String? {
        switch self {
            case .none: nil
            case .pinNamed(let name):
                "'\(name)' is not listed in persistent-workspaces, so it is dynamic and can shift or be collected when empty. Add it to persistent-workspaces to keep this rule's target fixed."
            case .numericPositional(let index):
                "'\(index)' is a numeric display position, not a fixed workspace: it shifts when workspaces reorder, even if listed in persistent-workspaces. Use a named persistent workspace for a fixed target."
            case .invalidName(let name):
                "'\(name)' is not a valid workspace name (\(WorkspaceName.parse(name).failureOrNil ?? "invalid workspace name")), so this rule cannot be saved or pinned. Edit the name."
        }
    }
}

/// The pin the user explicitly chose in the create dialog. `.none` is also
/// the autosave path: autosaving an existing rule never pins and never asks.
enum SettingsRulePinning: Equatable {
    case none
    case named(String)
    case upTo(Int)
}

/// A create-time decision plus the persistent names it was decided from.
struct SettingsRulePinOffer: Equatable {
    let decision: SettingsRulePinDecision
    let persistentNames: [String]

    var numericRangeAlreadyPinned: Bool {
        guard case .numericPositional(let count) = decision else { return false }
        return (1...count).allSatisfy { persistentNames.contains(String($0)) }
    }
}

struct SettingsRuleDraft: Equatable {
    var appId = ""
    var appIdRegex = ""
    var appRegex = ""
    var titleRegex = ""
    var workspace = ""
    var timing = "any"
    /// `if.app-has-other-windows`: "first" (false), "additional" (true) or "any" (absent).
    var appWindows = "any"
    var continues = false
    var guided: GuidedRuleActions?

    init(block: String) throws {
        guard let row = try TOMLTable(string: block)["on-window-detected"]?.array?.first?.table else {
            throw SettingsDisplayError("This rule needs the configuration editor.")
        }
        let match = row["if"]?.table
        appId = match?["app-id"]?.string ?? ""
        appIdRegex = match?["app-id-regex"]?.string ?? ""
        appRegex = match?["app-name-regex-substring"]?.string ?? ""
        titleRegex = match?["window-title-regex-substring"]?.string ?? ""
        workspace = match?["workspace"]?.string ?? ""
        timing = match?["during-winmux-startup"]?.bool.map { $0 ? "startup" : "runtime" } ?? "any"
        appWindows = match?["app-has-other-windows"]?.bool.map { $0 ? "additional" : "first" } ?? "any"
        continues = row["check-further-callbacks"]?.bool ?? false
        let commands = row["run"]?.string.map { [$0] } ?? row["run"]?.array?.compactMap(\.string) ?? []
        guided = GuidedRuleActions(commands: commands)
    }

    func edits(from original: SettingsRuleDraft) -> [SettingsConfigEdit] {
        var edits: [SettingsConfigEdit] = []
        for (key, value, old) in [
            ("app-id", appId, original.appId),
            ("app-id-regex", appIdRegex, original.appIdRegex),
            ("app-name-regex-substring", appRegex, original.appRegex),
            ("window-title-regex-substring", titleRegex, original.titleRegex),
            ("workspace", workspace, original.workspace),
        ] where value != old {
            edits.append(.init(section: "if", key: key, renderedValue: value.isEmpty ? nil : settingsQuotedString(value)))
        }
        if timing != original.timing {
            edits.append(.init(section: "if", key: "during-winmux-startup", renderedValue: timing == "any" ? nil : String(timing == "startup")))
        }
        if appWindows != original.appWindows {
            edits.append(.init(section: "if", key: "app-has-other-windows",
                               renderedValue: appWindows == "any" ? nil : String(appWindows == "additional")))
        }
        if continues != original.continues {
            edits.append(.init(section: nil, key: "check-further-callbacks", renderedValue: String(continues)))
        }
        if guided != original.guided, let guided {
            edits.append(.init(section: nil, key: "run", renderedValue: guided.rendered))
        }
        return edits
    }
}

@MainActor
@Observable
final class SettingsWindowRulesModel {
    private(set) var document = SettingsRuleDocument("")
    private(set) var rows: [SettingsRuleRow] = []
    private(set) var selection: Int?
    var draft: SettingsRuleDraft?
    private(set) var original: SettingsRuleDraft?
    var error: String?
    private let readText: () throws -> String
    init(readText: @escaping () throws -> String = { try ConfigFileStore.read(preferredEditableConfigUrl()) ?? "" }) {
        self.readText = readText
    }
    private(set) var isNewRule = false
    private(set) var isSaving = false
    private var attemptedDraft: SettingsRuleDraft?
    var isDirty: Bool { isNewRule || draft != original }

    func load() {
        guard !isDirty else { return }
        do {
            let text = try readText()
            document = SettingsRuleDocument(text)
            rows = document.entries.enumerated().map { SettingsRuleRow(id: $0.offset, block: $0.element.text) }
            let table = try TOMLTable(string: text)
            if let value = table["on-window-detected"], document.entries.isEmpty,
               value.array?.isEmpty != true {
                throw SettingsDisplayError("These rules use a custom TOML shape. Use the configuration editor to preserve them.")
            }
            if let selection, !document.entries.indices.contains(selection) { self.selection = nil }
            if let selection { try selectDraft(selection) }
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func select(_ index: Int) {
        guard !isDirty else { error = "Finish or discard the current rule before selecting another."; return }
        do { try selectDraft(index); error = nil } catch { self.error = error.localizedDescription }
    }

    private func selectDraft(_ index: Int) throws {
        let value = try SettingsRuleDraft(block: document.entries[index].text)
        attemptedDraft = nil
        selection = index; draft = value; original = value
    }

    func revert() {
        attemptedDraft = nil
        if isNewRule { isNewRule = false; selection = nil; draft = nil; original = nil }
        else { draft = original }
        load()
    }

    /// The one save funnel for creating a rule and for autosaving edits to an
    /// existing one. Only the create dialog passes a pinning; autosave uses
    /// the default, so it can never pin or prompt.
    func save(using model: ShortcutSettingsModel, pinning: SettingsRulePinning = .none) {
        guard !isSaving, let selection, let draft, let original else { return }
        isSaving = true
        attemptedDraft = draft
        let baseline = document
        let creating = isNewRule
        let settingIDs: Set<String> = pinning == .none
            ? ["on-window-detected"] : ["on-window-detected", "persistent-workspaces"]
        persistSettingsDocumentEdit(model: model, settingIDs: settingIDs, onSaved: { [weak self] in
            guard let self else { return }
            self.isSaving = false
            self.isNewRule = false
            self.original = draft
            do {
                self.document = SettingsRuleDocument(try self.readText())
                self.rows = self.document.entries.enumerated().map { SettingsRuleRow(id: $0.offset, block: $0.element.text) }
                self.load()
                self.autosave(using: model)
            } catch { self.error = error.localizedDescription }
        }, onFailure: { [weak self] error in
            self?.isSaving = false
            self?.error = error.localizedDescription
        }) { current in
            let block = creating ? Self.newRuleBlock : baseline.entries[selection].text
            let replacement = try SettingsRuleDocument.editing(block, edits: draft.edits(from: original))
            let result = creating
                ? try baseline.adding(replacement, in: current)
                : try baseline.replacing(selection, with: replacement, in: current)
            // Pin inside the same transform, from the current text, so the rule
            // and its pin land in one save and a concurrent persistent-workspaces
            // edit is preserved (and a name pinned meanwhile is not duplicated).
            switch pinning {
                case .none: return result
                case .named(let name): return PersistentWorkspacesDocument.pinning(name: name, in: result)
                case .upTo(let count): return PersistentWorkspacesDocument.pinning(upTo: count, in: result)
            }
        }
    }

    var canAutosave: Bool { !isNewRule && !isSaving && isDirty && draft != attemptedDraft }

    func autosave(using model: ShortcutSettingsModel) {
        guard canAutosave else { return }
        save(using: model)
    }

    /// The pin decision for the Create button, decided from the config text as
    /// it is now rather than the loaded baseline, so a workspace pinned (or
    /// unpinned) since the draft opened is not asked about wrongly.
    func createPinOffer() -> SettingsRulePinOffer {
        let text = (try? readText()) ?? document.text
        let names = PersistentWorkspacesDocument.persistentNames(in: text)
        return SettingsRulePinOffer(
            decision: .decide(workspace: draft?.guided?.workspace, persistentNames: names),
            persistentNames: names)
    }

    var guidedWorkspaceHint: String? {
        guard let workspace = draft?.guided?.workspace else { return nil }
        return SettingsRulePinDecision.decide(
            workspace: workspace,
            persistentNames: PersistentWorkspacesDocument.persistentNames(in: document.text)).hint
    }

    private static let newRuleBlock = "[[on-window-detected]]\nrun = 'layout tiling'\n"

    func add(command: String = "layout tiling", appID: String? = nil) {
        attemptedDraft = nil
        guard !isDirty else { error = "Finish or discard the current rule first."; return }
        load()
        guard error == nil else { return }
        do {
            let baseline = try SettingsRuleDraft(block: Self.newRuleBlock)
            var value = try SettingsRuleDraft(block: "[[on-window-detected]]\nrun = \(settingsQuotedString(command))\n")
            if let appID { value.appId = appID }
            selection = document.entries.count
            draft = value; original = baseline; isNewRule = true
        } catch { self.error = error.localizedDescription }
    }

    func change(using model: ShortcutSettingsModel, delete: Bool = false, offset: Int = 0) {
        guard let selection, !isDirty else { error = "Finish or discard the current rule first."; return }
        let baseline = document
        persistSettingsDocumentEdit(model: model, settingIDs: ["on-window-detected"], onSaved: { [weak self] in
            self?.selection = nil; self?.draft = nil; self?.original = nil; self?.load()
        }) { current in
            if delete { return try baseline.replacing(selection, with: nil, in: current) }
            return try baseline.moving(selection, by: offset, in: current)
        }
    }
}

struct SettingsWindowRulesView: View {
    var model: ShortcutSettingsModel
    var rules: SettingsWindowRulesModel
    var onRawEditor: () -> Void
    @State private var confirmsDelete = false
    @State private var pinOffer: SettingsRulePinOffer?
    @State private var previewWindow: UInt32?
    @State private var previewResult: String?
    @State private var previewGeneration = 0

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingToken.m) {
            HStack {
                Text("Window rules").font(.headline)
                Spacer()
                Menu("Add Rule") {
                    Button("Open App on Workspace…") {
                        chooseApp(for: "move-node-to-workspace " + settingsQuotedString(focus.workspace.name))
                    }
                    Button("Always Float App…") { chooseApp(for: "layout floating") }
                    Button("Sticky App…") { chooseApp(for: "ctl sticky") }
                    Button("Ignore App…") { chooseApp(for: "ctl ignore") }
                    Button("Custom Rule…") { rules.add() }
                }
                .accessibilityIdentifier("settings.rules.add")
            }.padding(.horizontal, SpacingToken.xl)
            DisclosureGroup("Advanced tools") {
                Button("Configuration editor…", action: onRawEditor)
                HStack {
                    Picker("Preview window", selection: $previewWindow) {
                        Text("Choose a window").tag(UInt32?.none)
                        ForEach(previewWindows, id: \.windowId) { window in
                            Text("\(window.app.name ?? "Unknown") · \(window.windowId)")
                                .tag(Optional(window.windowId))
                        }
                    }
                    Button("Preview loaded rules") { previewRules() }
                        .help("Uses current window state and loaded rules. Startup-only conditions are evaluated as runtime.")
                        .disabled(previewWindow == nil)
                }
                if let previewResult {
                    Text(previewResult).font(.callout).textSelection(.enabled)
                }
            }.padding(.horizontal, SpacingToken.xl)
            GeometryReader { geometry in
                if SettingsRulesLayout.usesSplit(width: geometry.size.width) {
                    HSplitView {
                        ruleTable.frame(minWidth: 240, idealWidth: 280)
                        ruleDetail.frame(minWidth: 400)
                    }
                } else {
                    VStack(spacing: 0) {
                        ruleTable.frame(height: min(180, max(100, geometry.size.height * 0.35)))
                        Divider()
                        ruleDetail
                    }
                }
            }
            if let error = rules.error {
                Text(error).foregroundStyle(Color.settingsStatusError).textSelection(.enabled).padding(.horizontal, SpacingToken.xl)
            }
            if rules.draft != nil { actionBar }
        }
        .disabled(model.savingSettingIDs.contains("on-window-detected"))
        .onChange(of: previewWindow) { previewGeneration += 1; previewResult = nil }
        .onAppear { rules.load() }
        .onChange(of: model.settingsRevision) { rules.load() }
        .alert("Delete this rule?", isPresented: $confirmsDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { rules.change(using: model, delete: true) }
        }
        .confirmationDialog(pinOfferTitle, isPresented: Binding(
            get: { pinOffer != nil },
            set: { if !$0 { pinOffer = nil } }
        ), titleVisibility: .visible) {
            if let pinOffer { pinOfferButtons(pinOffer) }
        } message: {
            if let pinOffer {
                Text(pinOfferMessage(pinOffer.decision))
                    .accessibilityIdentifier("settings.rules.pinOffer")
            }
        }
    }

    private var previewWindows: [Window] {
        Workspace.all.flatMap { $0.allLeafWindowsRecursive }.filter(\.isBound)
    }

    private func previewRules() {
        guard let id = previewWindow, let window = Window.get(byId: id) else {
            previewResult = "The selected window is no longer available."
            return
        }
        previewGeneration += 1
        let generation = previewGeneration
        previewResult = "Checking loaded rules…"
        Task { @MainActor in
            do {
                var lines: [String] = []
                for (index, rule) in config.onWindowDetected.enumerated() {
                    guard try await rule.matches(window) else { continue }
                    guard Window.get(byId: id) === window else { throw SettingsDisplayError("The window closed during preview.") }
                    let isDialog = (try? await (window as? MacWindow)?.isDialogHeuristic(getWindowLevel(for: id))) ?? false
                    let actions = windowRuleCommands(rule.run, isDialog: isDialog)
                    lines.append("Rule \(index + 1): " + (actions.isEmpty ? "No actions" : actions.prettyDescription))
                    if !rule.checkFurtherCallbacks { break }
                }
                guard generation == previewGeneration else { return }
                previewResult = lines.isEmpty ? "No loaded rules match this window." : lines.joined(separator: "\n")
            } catch {
                guard generation == previewGeneration else { return }
                previewResult = "Preview failed: \(error.localizedDescription)"
            }
        }
    }

    private var ruleTable: some View {
        Table(rules.rows, selection: Binding(get: { rules.selection }, set: { if let index = $0 { rules.select(index) } })) {
            TableColumn("Matches") { row in
                Text(row.matches).lineLimit(2).help(row.matches)
            }
            TableColumn("Actions") { row in
                Text(row.actions).font(.system(.body, design: .monospaced)).lineLimit(2).help(row.actions)
            }
        }
        .overlay {
            if rules.rows.isEmpty { Text("No window rules").foregroundStyle(.secondary).allowsHitTesting(false) }
        }
        .accessibilityLabel("Window rules")
    }

    @ViewBuilder private var ruleDetail: some View {
        if rules.draft != nil {
            Form {
                Section("Match windows") {
                    SettingsEditorField("App ID", prompt: "Any app", text: field(\.appId))
                    Button("Choose app…") { chooseApp() }
                    DisclosureGroup("Advanced matching") {
                        SettingsEditorField("App ID regex", prompt: "Any bundle ID", text: field(\.appIdRegex))
                        SettingsEditorField("App name regex", prompt: "Any app name", text: field(\.appRegex))
                        SettingsEditorField("Window title regex", prompt: "Any window title", text: field(\.titleRegex))
                        SettingsEditorField("Workspace", prompt: "Any workspace", text: field(\.workspace))
                        Picker("Timing", selection: field(\.timing)) {
                            Text("Any").tag("any"); Text("Startup").tag("startup"); Text("Runtime").tag("runtime")
                        }
                        Picker("App windows", selection: field(\.appWindows)) {
                            Text("Any window").tag("any")
                            Text("Only the app's first window").tag("first")
                            Text("Only additional windows").tag("additional")
                        }
                        SettingsDescription("The first window is the one an app opens when it launches; additional windows include login and dialog windows opened later.")
                        SettingsDescription("Regex matchers are case-insensitive. Empty fields match any value; all specified matchers must match.")
                    }
                }
                Section("Actions") {
                    if rules.draft?.guided != nil {
                        Picker("Layout", selection: guided(\.layout)) {
                            Text("Unchanged").tag(""); Text("Floating").tag("floating"); Text("Tiling").tag("tiling")
                        }
                        SettingsEditorField("Move window to workspace", prompt: "Keep its workspace", text: guided(\.workspace))
                        if let hint = rules.guidedWorkspaceHint { SettingsDescription(hint) }
                    } else {
                        SettingsDescription("Custom actions are preserved. Use Configuration editor to change them.")
                    }
                    Toggle("Continue to later matching rules", isOn: field(\.continues))
                }
            }.formStyle(.grouped)
                .disabled(rules.isSaving)
                .settingsAutosave(value: rules.draft, enabled: rules.canAutosave) { rules.autosave(using: model) }
        } else {
            VStack(spacing: SpacingToken.s) {
                Text(rules.rows.isEmpty ? "Add your first rule" : "Select a rule").font(.headline)
                Text("Rules apply to newly detected windows.").foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var actionBar: some View {
        VStack(alignment: .leading, spacing: SpacingToken.s) {
            Divider()
            HStack {
                if rules.isNewRule { Button("Create rule") { createRule() }.disabled(rules.isSaving) }
                if rules.isDirty { Button(rules.isNewRule ? "Cancel" : "Discard changes") { rules.revert() }.disabled(rules.isSaving) }
                if rules.isSaving { Text("Saving…").foregroundStyle(.secondary) }
                Spacer()
                Button("Move up") { rules.change(using: model, offset: -1) }.disabled((rules.selection ?? 0) == 0 || rules.isDirty)
                Button("Move down") { rules.change(using: model, offset: 1) }.disabled((rules.selection ?? 0) >= rules.document.entries.count - 1 || rules.isDirty)
                Button("Delete…", role: .destructive) { confirmsDelete = true }.disabled(rules.isDirty)
            }
            Text("Saved rules affect future window detections.").font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal, SpacingToken.xl).padding(.bottom, SpacingToken.m)
    }

    /// Creating is the one place a placement rule asks about pinning its
    /// target; autosaving edits to an existing rule never prompts.
    private func createRule() {
        let offer = rules.createPinOffer()
        if offer.decision == .none { rules.save(using: model) } else { pinOffer = offer }
    }

    private var pinOfferTitle: String {
        switch pinOffer?.decision {
            case .pinNamed(let name): "Pin workspace '\(name)'?"
            case .numericPositional(let index): "Workspace \(index) is a position, not a fixed workspace"
            case .invalidName: "Invalid workspace name"
            case .some(.none), nil: ""
        }
    }

    private func pinOfferMessage(_ decision: SettingsRulePinDecision) -> String {
        switch decision {
            case .none: ""
            case .pinNamed(let name):
                "This rule moves windows to '\(name)', which is not listed in persistent-workspaces. "
                    + "Without pinning, that workspace is dynamic and can shift or be collected when empty, "
                    + "so the rule may not keep landing in the same place. "
                    + "Pinning adds '\(name)' to persistent-workspaces in the same save."
            case .numericPositional(let index):
                "This rule moves windows to workspace \(index), a numeric display position. "
                    + "Positions shift when workspaces reorder, even if \(index) is listed in persistent-workspaces, "
                    + "and winmuxx doctor will still warn about this rule. "
                    + "For a fixed target, cancel and use a named persistent workspace. "
                    + "Pinning keeps workspaces 1 to \(index) available, "
                    + "but does not make this rule's target fixed."
            case .invalidName(let name):
                "'\(name)' is not a valid workspace name "
                    + "(\(WorkspaceName.parse(name).failureOrNil ?? "invalid workspace name")), "
                    + "so AbacaMux cannot save this rule or pin this workspace. "
                    + "Edit the workspace name and create the rule again."
        }
    }

    @ViewBuilder private func pinOfferButtons(_ offer: SettingsRulePinOffer) -> some View {
        switch offer.decision {
            case .none:
                Button("Cancel", role: .cancel) {}
            case .pinNamed(let name):
                Button("Pin and create") { pinOffer = nil; rules.save(using: model, pinning: .named(name)) }
                Button("Create without pinning") { pinOffer = nil; rules.save(using: model) }
                Button("Cancel", role: .cancel) {}
            case .numericPositional(let index):
                if !offer.numericRangeAlreadyPinned {
                    Button("Pin workspaces 1\u{2013}\(index) and create") {
                        pinOffer = nil; rules.save(using: model, pinning: .upTo(index))
                    }
                }
                Button("Create anyway") { pinOffer = nil; rules.save(using: model) }
                Button("Cancel", role: .cancel) {}
            case .invalidName:
                Button("Cancel", role: .cancel) {}
        }
    }

    private func field<T>(_ path: WritableKeyPath<SettingsRuleDraft, T>) -> Binding<T> {
        let initial = rules.draft![keyPath: path]
        return Binding(get: { rules.draft?[keyPath: path] ?? initial }, set: { rules.draft?[keyPath: path] = $0 })
    }

    private func guided(_ path: WritableKeyPath<GuidedRuleActions, String>) -> Binding<String> {
        Binding(get: { rules.draft?.guided?[keyPath: path] ?? "" }, set: { rules.draft?.guided?[keyPath: path] = $0 })
    }

    private func chooseApp(for command: String? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
            if let command { rules.add(command: command, appID: id) }
            else { rules.draft?.appId = id }
        }
    }
}
