import AppKit
import Common
import Foundation
import HotKey
import TOMLKit

@MainActor
final class HotkeyState {
    var hotkeys: [String: CarbonHotKey] = [:]
    var sideFilteredBindings: [Int64: [HotkeyBinding]] = [:]
    var activeTapBindings: [TapModifierKey: TapBinding] = [:]
    var pendingTapBindings: [TapModifierKey: TapBinding] = [:]
    var pressedTapModifiers: Set<TapModifierKey> = []
    /// When each pending tap's modifier went down; a hold past `tapBindingMaxHold` is no tap.
    var tapPressedAt: [TapModifierKey: ContinuousClock.Instant] = [:]
    var tapTriggerCount = 0
    var hotkeysSuspended = false
    var sequenceBindingsPrefixKeys: Set<Key> = []
    /// Matcher snapshot for the active mode, rebuilt by `activateMode` (the
    /// one funnel every mode switch, config reload and enable/disable goes
    /// through) so the per-keydown path is dictionary/set lookups instead of
    /// copying the whole Config and scanning every binding. Invalidated by
    /// the next `activateMode`/`resetHotKeys`; config only changes through
    /// a reload, which always re-activates a mode before keys are matched.
    var sequenceBindingsByPath: [[Key]: SequenceBinding] = [:]
    /// Every proper prefix of a sequence path (length >= 1): `next` is in
    /// here iff some longer sequence starts with `next`.
    var sequencePrefixPaths: Set<[Key]> = []
    /// Plain (unmodified) direct chord keys, for the arming-prefix rule.
    var plainDirectBindingKeys: Set<Key> = []
    /// All direct bindings by Carbon key code, for exit-on-unbound-key.
    var bindingsByKeyCode: [Int64: [HotkeyBinding]] = [:]
    var modifierSidesSnapshot = ModifierSides()
    var activeModeTimeoutMs = 0
    var activeModeExitOnUnboundKey = false
    /// Keys matched so far toward a sequence binding in the active mode
    /// (empty = no sequence in progress). Each step must land within the
    /// mode's own timeout of the previous one (see `sequenceIsFresh`).
    var sequenceProgress: [Key] = []
    var sequenceProgressTime: DispatchTime? = nil
    let modeSession = ModeSession()
    var activeMode: String? = mainModeId
    var pendingUnboundModeExit = false
    var unboundPassthroughKeyCode: Int64?
    var unboundPassthroughGeneration: UInt64 = 0

    isolated deinit {
        for key in hotkeys.values { key.invalidate() }
    }
}

@MainActor private var hotkeyState: HotkeyState { runtime.hotkeys }
@MainActor var sequenceBindingsPrefixKeys: Set<Key> {
    get { hotkeyState.sequenceBindingsPrefixKeys }
    set { hotkeyState.sequenceBindingsPrefixKeys = newValue }
}
/// A tap fires on release, unless another key or modifier was involved or it was held this long.
private let tapBindingMaxHold: Duration = .milliseconds(300)

/// Whether the in-progress sequence is still inside its window. The window
/// is the mode's own inactivity timeout, so the HUD can be read at the pace
/// the mode itself allows; a timeout of 0 disables expiry for both. The
/// mode deadline is re-armed by every accepted sequence step, so in a timed
/// mode the sequence and the mode expire together.
@MainActor func sequenceIsFresh(mode: Mode) -> Bool {
    sequenceIsFresh(timeoutMs: mode.timeoutMs)
}

@MainActor private func sequenceIsFresh(timeoutMs: Int) -> Bool {
    guard !hotkeyState.sequenceProgress.isEmpty else { return false }
    guard timeoutMs > 0 else { return true }
    guard let time = hotkeyState.sequenceProgressTime else { return false }
    return DispatchTime.now().uptimeNanoseconds - time.uptimeNanoseconds
        < UInt64(timeoutMs) * 1_000_000
}

@MainActor func resetHotKeys() {
    SideFilteredHotkeys.shared.stopRecovery()
    hotkeyState.pendingUnboundModeExit = false
    hotkeyState.unboundPassthroughKeyCode = nil
    hotkeyState.modeSession.invalidate()
    TrayMenuModel.shared.modePresentation = nil
    // Explicitly unregister all hotkeys before dropping the map; a handler may still hold a key alive.
    for (_, key) in hotkeyState.hotkeys {
        key.invalidate()
    }
    hotkeyState.hotkeys = [:]
    hotkeyState.activeTapBindings = [:]
    hotkeyState.sideFilteredBindings = [:]
    hotkeyState.pendingTapBindings = [:]
    hotkeyState.pressedTapModifiers = []
    sequenceBindingsPrefixKeys = []
    hotkeyState.sequenceBindingsByPath = [:]
    hotkeyState.sequencePrefixPaths = []
    hotkeyState.plainDirectBindingKeys = []
    hotkeyState.bindingsByKeyCode = [:]
    hotkeyState.activeModeTimeoutMs = 0
    hotkeyState.activeModeExitOnUnboundKey = false
    hotkeyState.sequenceProgressTime = nil
    hotkeyState.sequenceProgress = []
    hotkeyState.hotkeysSuspended = false
    // No mode is active between reset and the reload's activateMode, so
    // nothing needs the consuming tap until then.
    SideFilteredHotkeys.shared.disable()
    ModeHintPanel.shared.hide()
}

@MainActor var activeMode: String? {
    get { hotkeyState.activeMode }
    set { hotkeyState.activeMode = newValue }
}
@MainActor func setHotkeysSuspended(_ suspended: Bool) {
    if hotkeyState.hotkeysSuspended == suspended { return }
    hotkeyState.hotkeysSuspended = suspended
    hotkeyState.pendingUnboundModeExit = false
    hotkeyState.unboundPassthroughKeyCode = nil
    if suspended {
        hotkeyState.pendingTapBindings = [:]
        hotkeyState.pressedTapModifiers = []
        hotkeyState.tapPressedAt = [:]
        // Suspended hotkeys are dead hotkeys: forget any partial sequence
        // and take the HUD down with them.
        hotkeyState.sequenceProgress = []
        hotkeyState.sequenceProgressTime = nil
    }
    applyHotkeyEnabledState()
    hotkeyState.modeSession.activate()
    updateModePresentation()
    ModeHintPanel.shared.update()
}

struct UnknownModeError: LocalizedError {
    let mode: String
    var errorDescription: String? {
        "Mode '\(mode)' does not exist in the configuration; staying in the current mode"
    }
}

@MainActor func activateMode(_ targetMode: String?, preservingUnboundKey: Bool = false, runCallbacks: Bool = true) async throws {
    // Validate before touching any state: an unknown target used to swap in
    // an empty binding table and silently kill every hotkey. `nil` is the
    // disabled state, and a config with no modes at all keeps its legacy
    // empty `main` so modeless configs still load and reload.
    if let targetMode, config.modes[targetMode] == nil,
       !(targetMode == mainModeId && config.modes.isEmpty) {
        // No UI here: the caller decides how to surface it (a binding shows
        // one notice, the CLI prints the error, a URL shows one notice).
        // Presenting here as well doubled the popup for bindings.
        throw UnknownModeError(mode: targetMode)
    }
    hotkeyState.pendingUnboundModeExit = false
    if !preservingUnboundKey { hotkeyState.unboundPassthroughKeyCode = nil }
    let owner = runtime
    let previousMode = activeMode
    let mode = targetMode.flatMap { config.modes[$0] }
    let targetBindings = mode?.bindings ?? [:]
    hotkeyState.sideFilteredBindings = Dictionary(grouping: targetBindings.values.filter { config.modifierSides.restricts($0.modifiers) },
        by: { Int64($0.keyCode.carbonKeyCode) })
    hotkeyState.activeTapBindings = mode?
        .tapBindings
        .values
        .reduce(into: [:]) { $0[$1.trigger] = $1 } ?? [:]
    hotkeyState.pendingTapBindings = [:]
    hotkeyState.pressedTapModifiers = []
    for binding in targetBindings.values where !config.modifierSides.restricts(binding.modifiers) && !hotkeyState.hotkeys.keys.contains(binding.descriptionWithKeyCode) {
        hotkeyState.hotkeys[binding.descriptionWithKeyCode] = runtime.carbonHotkeys.makeHotKey(key: binding.keyCode, modifiers: binding.modifiers, keyDownHandler: { [weak owner] in
            let generation = MainActor.assumeIsolated { owner?.hotkeys.modeSession.generation }
            Task { @MainActor in
                guard let owner else { return }
                owner.withValue {
                    if hotkeyState.hotkeysSuspended || generation != hotkeyState.modeSession.generation { return }
                    noteTapBindingKeyDown()
                    guard let current = activeMode.flatMap({ config.modes[$0] })?.bindings[binding.descriptionWithKeyCode] else { return }
                    triggerBinding(current.descriptionWithKeyNotation, current.commands)
                }
            }
        })
    }
    // Precompute the matcher snapshot for this mode (see HotkeyState).
    sequenceBindingsPrefixKeys = []
    hotkeyState.sequenceProgressTime = nil
    hotkeyState.sequenceProgress = []
    hotkeyState.sequenceBindingsByPath = [:]
    hotkeyState.sequencePrefixPaths = []
    if let seqBindings = mode?.sequenceBindings.values {
        for seq in seqBindings {
            if let prefix = seq.prefix { sequenceBindingsPrefixKeys.insert(prefix) }
            hotkeyState.sequenceBindingsByPath[seq.path] = seq
            for length in 1 ..< seq.path.count {
                hotkeyState.sequencePrefixPaths.insert(Array(seq.path.prefix(length)))
            }
        }
    }
    hotkeyState.plainDirectBindingKeys = Set(targetBindings.values.lazy
        .filter { $0.modifiers.intersection([.command, .control, .option, .shift]).isEmpty }
        .map(\.keyCode))
    hotkeyState.bindingsByKeyCode = Dictionary(grouping: targetBindings.values,
        by: { Int64($0.keyCode.carbonKeyCode) })
    hotkeyState.modifierSidesSnapshot = config.modifierSides
    hotkeyState.activeModeTimeoutMs = mode?.timeoutMs ?? 0
    hotkeyState.activeModeExitOnUnboundKey = mode?.exitOnUnboundKey ?? false
    // Sequence matching lives in the consuming event tap (see
    // SideFilteredHotkeys.handle), so a mode with sequences needs the tap
    // just as much as side-filtered chords or exit-on-unbound-key do. A
    // mode needing none of them takes the tap out of the keyboard path
    // entirely; the next activateMode that needs it re-installs it.
    let needsTap = mode?.exitOnUnboundKey == true || mode?.sequenceBindings.isEmpty == false
        || targetBindings.values.contains(where: { config.modifierSides.restricts($0.modifiers) })
    if needsTap {
        if !SideFilteredHotkeys.shared.install() {
            MessageModel.shared.message = Message(description: "Keyboard shortcuts", body: "Could not install keyboard event handling for sequence shortcuts, side-filtered shortcuts or exiting on unbound keys. Check AbacaMux Accessibility access, then reload the configuration.")
        }
    } else if hotkeyState.unboundPassthroughKeyCode != nil {
        SideFilteredHotkeys.shared.disableAfterUnboundPassThrough()
    } else {
        SideFilteredHotkeys.shared.disable()
    }
    let oldMode = activeMode
    activeMode = targetMode
    if oldMode != targetMode { runtime.publicState.previousMode = oldMode }
    applyHotkeyEnabledState()
    hotkeyState.modeSession.activate(preservingAcceptedWork: true)
    updateModePresentation()
    ModeHintPanel.shared.update()
    if oldMode != targetMode {
        broadcastEvent(.modeChanged(mode: targetMode))
        if runCallbacks && !config.onModeChanged.isEmpty {
            guard let token: RunSessionGuard = .isServerEnabled else { return }
            let context = hookEnvironment(event: "mode-changed", previousMode: previousMode)
            let modeSession = hotkeyState.modeSession
            let activity = modeSession.begin(expected: modeSession.generation)
            defer { if let activity { modeSession.finish(activity) } }
            let commands = config.onModeChanged
            try await runLightSession(.onModeChanged, token) {
                _ = try await commands.runCmdSeq(context, .emptyStdin)
            }
        }
    }
}

@MainActor private func triggerBinding(_ binding: String, _ commands: [any Command]) {
    if hotkeyState.hotkeysSuspended || hotkeyState.pendingUnboundModeExit || hotkeyState.unboundPassthroughKeyCode != nil { return }
    let owner = runtime
    let session = hotkeyState.modeSession
    let expected = session.generation
    guard let token = session.begin(expected: expected) else { return }
    Task {
        await owner.withValue {
            defer { session.finish(token) }
            guard session.generation == token.generation else { return }
            if let activeMode {
                broadcastEvent(.bindingTriggered(
                    mode: activeMode,
                    binding: binding,
                ))
                do {
                    try await runCommandSession(
                        .hotkeyBinding,
                        .checkServerIsEnabledOrDie(),
                        isQuery: commands.allSatisfy { $0.isQuery || $0.isPresentation },
                        shouldSchedulePostRefresh: !commands.canSkipPostCommandRefresh
                    ) { () throws in
                        let result = try await commands.runCmdSeq(.defaultEnv, .emptyStdin)
                        showShortcutFailure(binding, result)
                    }
                } catch {
                    recordSessionFailure(error, .hotkeyBinding)
                    if !(error is CancellationError) {
                        NoticePanel.shared.show(title: "\(binding) failed", body: error.localizedDescription, seconds: 2.5)
                    }
                }
            }
        }
    }
}

/// A shortcut has no terminal to print to, so its error shows briefly on screen.
/// Failures without a message (an ordinary no-op) stay silent unless the
/// no-op beep is on, so a dead-feeling shortcut is distinguishable from a missing one.
@MainActor func showShortcutFailure(_ binding: String, _ result: CmdResult) {
    guard result.exitCode != 0 else { return }
    if let message = result.stderr.first(where: { !$0.isEmpty }) {
        NoticePanel.shared.show(title: "\(binding) did not run", body: message, seconds: 2.5)
    } else if config.noopBeep {
        NSSound.beep()
    }
}

/// Arms sequence matching at a prefix key (used by tests). Real key events
/// go through `handleSequenceKeyDown`, which arms on the same keys.
@MainActor func noteSequencePrefixKeyPressed(_ prefix: Key) {
    hotkeyState.sequenceProgress = [prefix]
    hotkeyState.sequenceProgressTime = DispatchTime.now()
    hotkeyState.modeSession.noteActivity()
    ModeHintPanel.shared.showSequenceContinuation(path: [prefix])
}

@MainActor private func clearSequenceProgress(restartTimeoutBar: Bool = false) {
    hotkeyState.sequenceProgress = []
    hotkeyState.sequenceProgressTime = nil
    // Back to the root layer (or hidden, when the HUD is not showing).
    ModeHintPanel.shared.update(restartTimeoutBar: restartTimeoutBar)
}

/// Advances multi-level sequence matching (`g-w-1` style) for one key down.
/// Called from the consuming event tap (SideFilteredHotkeys) for every key
/// event, so matched keys never reach the focused app; the global/local
/// monitors deliberately do not call this, or a key would advance twice.
/// Returns true if the event was consumed: an exact match, a continuation
/// step, Backspace stepping back, or arming a fresh prefix. The one
/// exception is an arming prefix that also has a direct plain chord binding
/// (the `esc = 'mode main'` pattern): that key is left for Carbon or the
/// side-filtered path to consume and fire, and the sequence stays armed.
///
/// Sequence steps are plain keys, so a keydown carrying Command, Control,
/// Option or Shift never arms or advances a sequence (the notation has no
/// shifted step; Caps Lock and the function/numeric-pad flags that arrow
/// and F keys carry are not modifiers for this purpose), and key repeat
/// never advances one either, so holding a key cannot complete a sequence.
/// An expired or invalid step forgets the partial sequence, returns the HUD
/// to the root layer, and the same keydown is then reprocessed as a
/// possible new prefix.
@MainActor func handleSequenceKeyDown(keyCode: Int64, flags: NSEvent.ModifierFlags, isRepeat: Bool) -> Bool {
    guard !hotkeyState.hotkeysSuspended, hotkeyState.unboundPassthroughKeyCode == nil,
          TrayMenuModel.shared.isEnabled, !isRepeat else { return false }
    guard flags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
    guard !hotkeyState.sequenceBindingsByPath.isEmpty,
          let key = Key(carbonKeyCode: UInt32(truncatingIfNeeded: keyCode)) else { return false }

    if !hotkeyState.sequenceProgress.isEmpty {
        if sequenceIsFresh(timeoutMs: hotkeyState.activeModeTimeoutMs) {
            // Backspace steps back one layer (LeaderKey/Tuna-style); it is
            // consumed whenever a sequence is in progress, never passed on.
            if key == .delete {
                hotkeyState.sequenceProgress.removeLast()
                hotkeyState.sequenceProgressTime = DispatchTime.now()
                hotkeyState.modeSession.noteActivity()
                if hotkeyState.sequenceProgress.isEmpty {
                    clearSequenceProgress(restartTimeoutBar: true)
                } else {
                    ModeHintPanel.shared.showSequenceContinuation(path: hotkeyState.sequenceProgress)
                }
                return true
            }
            let next = hotkeyState.sequenceProgress + [key]
            if let exact = hotkeyState.sequenceBindingsByPath[next] {
                clearSequenceProgress(restartTimeoutBar: true)
                triggerBinding(exact.descriptionWithKeyNotation, exact.commands)
                return true
            }
            if hotkeyState.sequencePrefixPaths.contains(next) {
                hotkeyState.sequenceProgress = next
                hotkeyState.sequenceProgressTime = DispatchTime.now()
                hotkeyState.modeSession.noteActivity()
                ModeHintPanel.shared.showSequenceContinuation(path: next)
                return true
            }
        }
        // Expired or invalid: forget the partial sequence and fall through
        // so this same keydown can arm a new sequence.
        clearSequenceProgress()
    }

    if sequenceBindingsPrefixKeys.contains(key) {
        hotkeyState.sequenceProgress = [key]
        hotkeyState.sequenceProgressTime = DispatchTime.now()
        hotkeyState.modeSession.noteActivity()
        ModeHintPanel.shared.showSequenceContinuation(path: [key])
        return !hotkeyState.plainDirectBindingKeys.contains(key)
    }
    return false
}

@MainActor func noteTapBindingKeyDown() {
    if hotkeyState.hotkeysSuspended { return }
    // Called for every key/pointer event; assigning an empty dictionary
    // each time is pure churn when no tap is pending (the common case).
    if !hotkeyState.pendingTapBindings.isEmpty {
        hotkeyState.pendingTapBindings = [:]
    }
}

@MainActor func noteTapBindingFlagsChanged(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
    if hotkeyState.hotkeysSuspended || hotkeyState.pendingUnboundModeExit || hotkeyState.unboundPassthroughKeyCode != nil { return }
    if hotkeyState.activeTapBindings.isEmpty && hotkeyState.pendingTapBindings.isEmpty { return }
    guard let tapModifier = TapModifierKey(keyCode: keyCode) else { return }

    // Rebuild the pressed-modifier state from the event snapshot instead of only
    // applying the single changed key. macOS can occasionally drop a modifier
    // release event; if that happens, a stale entry here makes later single-key
    // tap launchers look like multi-modifier chords and they stop firing.
    hotkeyState.pressedTapModifiers = tapModifiersPressed(in: modifierFlags)

    if hotkeyState.pressedTapModifiers.contains(tapModifier) {
        let hadOtherPressedModifiers = !hotkeyState.pressedTapModifiers.subtracting([tapModifier]).isEmpty
        hotkeyState.pendingTapBindings = [:]
        if !hadOtherPressedModifiers, let binding = hotkeyState.activeTapBindings[tapModifier] {
            hotkeyState.pendingTapBindings[tapModifier] = binding
            hotkeyState.tapPressedAt[tapModifier] = .now
        }
        return
    }

    let pressedAt = hotkeyState.tapPressedAt.removeValue(forKey: tapModifier)
    if let binding = hotkeyState.pendingTapBindings.removeValue(forKey: tapModifier),
       hotkeyState.pressedTapModifiers.isEmpty,
       let pressedAt, pressedAt.duration(to: .now) <= tapBindingMaxHold {
        hotkeyState.tapTriggerCount += 1
        triggerBinding(binding.descriptionWithKeyNotation, binding.commands)
    }
}

private func tapModifiersPressed(in modifierFlags: NSEvent.ModifierFlags) -> Set<TapModifierKey> {
    Set(TapModifierKey.allCases.filter { $0.isPressed(in: modifierFlags) })
}

@MainActor private func applyHotkeyEnabledState() {
    let targetBindings = activeMode.flatMap { config.modes[$0] }?.bindings ?? [:]
    for (binding, key) in hotkeyState.hotkeys {
        key.isEnabled = !hotkeyState.hotkeysSuspended && !hotkeyState.pendingUnboundModeExit && hotkeyState.unboundPassthroughKeyCode == nil && targetBindings[binding].map { !config.modifierSides.restricts($0.modifiers) } == true
    }
    TrayMenuModel.shared.shortcutRegistrationRevision &+= 1
}

@MainActor func carbonHotkeyRegistration(for binding: HotkeyBinding) -> (status: CarbonHotkeyRegistrationStatus, isSuspended: Bool)? {
    guard let hotkey = hotkeyState.hotkeys[binding.descriptionWithKeyCode] else { return nil }
    return (hotkey.registrationStatus, hotkeyState.hotkeysSuspended)
}

@MainActor func tapBindingPressedModifiersForTests() -> Set<TapModifierKey> {
    hotkeyState.pressedTapModifiers
}

@MainActor func tapBindingTriggerCountForTests() -> Int {
    hotkeyState.tapTriggerCount
}

@MainActor func hasPendingTapBindingForTests() -> Bool {
    !hotkeyState.pendingTapBindings.isEmpty
}

@MainActor func sideFilteredBinding(keyCode: Int64, flags: NSEvent.ModifierFlags) -> HotkeyBinding? {
    guard !hotkeyState.hotkeysSuspended, !hotkeyState.pendingUnboundModeExit, hotkeyState.unboundPassthroughKeyCode == nil, TrayMenuModel.shared.isEnabled, activeMode != nil else { return nil }
    return hotkeyState.sideFilteredBindings[keyCode]?.first { hotkeyState.modifierSidesSnapshot.matches($0.modifiers, flags: flags) }
}

/// Observe before Carbon dispatch, but let the original event reach its app.
/// Disable the old layer immediately and activate main on the next actor turn.
/// Keep shortcuts disabled through key-up: Carbon dispatch can happen after that
/// turn, so merely deferring activation does not protect the original key-down.
@MainActor @discardableResult
func exitModeForUnboundKey(keyCode: Int64, flags: NSEvent.ModifierFlags) -> Bool {
    guard !hotkeyState.hotkeysSuspended, !hotkeyState.pendingUnboundModeExit,
          TrayMenuModel.shared.isEnabled, let name = activeMode, name != mainModeId,
          hotkeyState.activeModeExitOnUnboundKey else { return false }
    if hotkeyState.bindingsByKeyCode[keyCode]?.contains(where: {
        hotkeyState.modifierSidesSnapshot.matches($0.modifiers, flags: flags)
    }) == true { return false }
    // Preserve sequence prefixes and a valid pending continuation. The tap
    // runs sequence matching first, so most of these keys never reach here;
    // this still covers an arming prefix left unconsumed for its direct
    // chord binding, and keeps the check correct for any caller order.
    let plain = flags.intersection([.command, .control, .option, .shift]).isEmpty
    // Backspace steps back a layer mid-sequence (see handleSequenceKeyDown).
    if plain, keyCode == Int64(Key.delete.carbonKeyCode),
       sequenceIsFresh(timeoutMs: hotkeyState.activeModeTimeoutMs) {
        return false
    }
    if plain, sequenceBindingsPrefixKeys.contains(where: { Int64($0.carbonKeyCode) == keyCode }) { return false }
    if plain, sequenceIsFresh(timeoutMs: hotkeyState.activeModeTimeoutMs),
       let key = Key(carbonKeyCode: UInt32(truncatingIfNeeded: keyCode)),
       hotkeyState.sequencePrefixPaths.contains(hotkeyState.sequenceProgress + [key])
           || hotkeyState.sequenceBindingsByPath[hotkeyState.sequenceProgress + [key]] != nil {
        return false
    }
    let owner = runtime
    hotkeyState.pendingUnboundModeExit = true
    hotkeyState.unboundPassthroughKeyCode = keyCode
    hotkeyState.unboundPassthroughGeneration &+= 1
    hotkeyState.modeSession.invalidate()
    let generation = hotkeyState.modeSession.generation
    for key in hotkeyState.hotkeys.values { key.isEnabled = false }
    hotkeyState.pendingTapBindings = [:]
    owner.task {
        guard hotkeyState.modeSession.generation == generation, hotkeyState.pendingUnboundModeExit else { return }
        do { try await activateMode(mainModeId, preservingUnboundKey: true) }
        catch { NSLog("AbacaMux unbound-key mode exit failed: %@", String(describing: error)) }
    }
    return true
}

/// Observe key-up before forwarding it, but restore shortcuts only after returning
/// from the tap. Registering Carbon inside this callback can treat the original
/// chord as still held and immediately consume it. A nil key handles tap recovery.
@MainActor func finishUnboundKeyPassThrough(keyCode: Int64?) {
    guard let held = hotkeyState.unboundPassthroughKeyCode,
          keyCode == nil || keyCode == held else { return }
    let generation = hotkeyState.unboundPassthroughGeneration
    runtime.task {
        guard hotkeyState.unboundPassthroughGeneration == generation,
              hotkeyState.unboundPassthroughKeyCode == held else { return }
        hotkeyState.unboundPassthroughKeyCode = nil
        applyHotkeyEnabledState()
        // The tap may have been kept alive only to see this key-up.
        if !SideFilteredHotkeys.shared.isTapEnabled {
            SideFilteredHotkeys.shared.disable()
        }
    }
}

@MainActor func handleSideFilteredKeyDown(keyCode: Int64, flags: NSEvent.ModifierFlags) -> Bool {
    guard let binding = sideFilteredBinding(keyCode: keyCode, flags: flags) else { return false }
    noteTapBindingKeyDown()
    triggerBinding(binding.descriptionWithKeyNotation, binding.commands)
    return true
}
