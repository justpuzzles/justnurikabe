import SwiftUI

/// What the board screen offers the menu bar. Published by `GameView` with
/// `focusedSceneValue` on the Mac only, so the menu items act on the game in
/// the front window and grey out when no board is showing.
struct BoardActions: Equatable {
    var canUndo: Bool
    var undo: () -> Void
    var canRedo: Bool
    var redo: () -> Void
    var canHint: Bool
    var hint: () -> Void
    var canClear: Bool
    var clear: () -> Void
    /// Trial mode (1.3).
    var canTry: Bool = false
    var tryIdea: () -> Void = {}
    var isTrying: Bool = false
    var keepTrial: () -> Void = {}
    var discardTrial: () -> Void = {}

    /// By the flags alone. The closures are new on every redraw, and a
    /// focused value that never compares equal is republished on every redraw
    /// (Numeriqo's board screen then never went idle).
    static func == (a: BoardActions, b: BoardActions) -> Bool {
        a.canUndo == b.canUndo && a.canRedo == b.canRedo && a.canHint == b.canHint
            && a.canClear == b.canClear && a.canTry == b.canTry && a.isTrying == b.isTrying
    }
}

extension FocusedValues {
    @Entry var boardActions: BoardActions?
}

#if os(macOS)
/// The Mac's menu bar: Undo and Redo replace the Edit menu's (there is no
/// text to edit anywhere in the app), Hint and Clear Board get a Game menu.
/// ⇧⌘H, because ⌘H is the system's Hide. Clear Board has no shortcut: it
/// wipes the board and is one stray chord away from undoing an evening.
struct GameCommands: Commands {
    @FocusedValue(\.boardActions) private var actions

    var body: some Commands {
        // One chart, one window: two windows would share one save slot.
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .undoRedo) {
            Button("Undo Mark") { actions?.undo() }
                .keyboardShortcut("z")
                .disabled(!(actions?.canUndo ?? false))
            Button("Redo Mark") { actions?.redo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!(actions?.canRedo ?? false))
        }
        CommandMenu("Game") {
            Button("Hint") { actions?.hint() }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .disabled(!(actions?.canHint ?? false))
            Divider()
            Button("Try an Idea") { actions?.tryIdea() }
                .keyboardShortcut("t")
                .disabled(!(actions?.canTry ?? false))
            Button("Keep the Idea") { actions?.keepTrial() }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!(actions?.isTrying ?? false))
            Button("Discard the Idea") { actions?.discardTrial() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(!(actions?.isTrying ?? false))
            Divider()
            Button("Clear Board") { actions?.clear() }
                .disabled(!(actions?.canClear ?? false))
        }
    }
}
#endif
