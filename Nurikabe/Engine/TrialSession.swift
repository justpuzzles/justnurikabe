import Foundation

/// Trial mode (1.3), 仮置き: "what if this cell is sea?" played out in
/// pencil, then kept or thrown away in one step. The top request in Japanese
/// reviews of Nurikabe apps.
///
/// The session remembers the marks when the trial began and how deep the
/// undo stack was. Everything marked after that is tentative: Keep forgets
/// the session (the marks stay, ordinary and undoable), Discard puts the
/// remembered marks back and drops the undo entries made since. Undo cannot
/// reach past the start while a trial is open, so the two never disagree.
///
/// Generic over the position and Foundation-only: the same type as Just
/// Hashi's and Just Shikaku's 1.3, kept identical so it can move into PuzzleKit.
nonisolated struct TrialSession<Board: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    /// The position when the trial began.
    let base: Board
    /// The undo stack's depth when the trial began.
    let undoDepth: Int

    /// Whether an undo stack of this depth may pop: only entries made inside
    /// the trial can be undone while it is open.
    func canUndo(stackDepth: Int) -> Bool {
        stackDepth > undoDepth
    }
}

extension TrialSession where Board == [Mark] {
    /// Cells whose mark differs from where the trial began: drawn in pencil.
    nonisolated func tentativeCells(in marks: [Mark]) -> Set<Int> {
        Set(marks.indices.filter { $0 < base.count && marks[$0] != base[$0] })
    }
}
