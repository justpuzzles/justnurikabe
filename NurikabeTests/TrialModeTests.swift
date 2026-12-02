import Foundation
import Testing
@testable import Nurikabe

/// 1.3: pencil marks (trial mode), saves that keep undo, a save per daily,
/// the archive, and the 1.2 bugs found in the audit.
@Suite("Trial mode and 1.3 fixes") @MainActor
struct TrialModeTests {

    private func game(kind: GameKind = .random(size: .five, tier: .steady)) -> NurikabeGame {
        NurikabeGame(puzzle: BakedPuzzles.puzzle(size: .five), kind: kind, grade: .steady)
    }

    private func blanks(_ g: NurikabeGame) -> [Int] {
        g.marks.indices.filter { g.marks[$0] == .unknown }
    }

    /// One tap: blank → sea.
    private func tap(_ g: NurikabeGame, _ i: Int) {
        g.beginStroke(at: i); g.endStroke()
    }

    /// Marks every blank as the solution has it, one cell at a time.
    private func solve(_ g: NurikabeGame) {
        for i in blanks(g) {
            g.set(i, to: g.puzzle.solution[i] ? .land : .sea)
        }
    }

    // MARK: Trial

    @Test func discardPutsTheChartBackAsItWas() {
        let g = game()
        let b = blanks(g)
        tap(g, b[0])
        let before = g.marks
        g.beginTrial()
        tap(g, b[1]); tap(g, b[2])
        #expect(g.tentativeCells == [b[1], b[2]])
        g.discardTrial()
        #expect(g.marks == before)
        #expect(!g.isTrying)
        #expect(g.tentativeCells.isEmpty)
        g.undo()
        #expect(g.marks == g.puzzle.initialMarks, "the trial's undo steps went with it")
        #expect(!g.canUndo)
    }

    @Test func undoStopsAtTheStartOfATrial() {
        let g = game()
        let b = blanks(g)
        tap(g, b[0])
        g.beginTrial()
        #expect(!g.canUndo)
        tap(g, b[1])
        #expect(g.canUndo)
        g.undo()
        #expect(!g.canUndo)
        g.undo()
        #expect(g.marks[b[0]] == .sea, "undo never reaches past the trial")
    }

    @Test func keepMakesPencilInk() {
        let g = game()
        let b = blanks(g)
        g.beginTrial()
        tap(g, b[0])
        g.keepTrial()
        #expect(!g.isTrying)
        #expect(g.tentativeCells.isEmpty)
        #expect(g.marks[b[0]] == .sea)
        g.undo()
        #expect(g.marks[b[0]] == .unknown)
    }

    @Test func aTrialThatSolvesTheBoardIsKept() {
        let g = game()
        g.beginTrial()
        solve(g)
        #expect(g.isSolved)
        #expect(!g.isTrying)
    }

    @Test func pencilMarksEarnNoMastery() async {
        let g = game()
        var credited: [Technique] = []
        g.onCredit = { credited.append($0) }
        g.beginTrial()
        solve(g)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(credited.isEmpty)
        #expect(g.creditedCells.isEmpty)
    }

    // MARK: Saves

    @Test func aSaveKeepsUndoRedoAndTheTrial() throws {
        let g = game()
        let b = blanks(g)
        tap(g, b[0]); tap(g, b[1])
        g.undo()
        g.beginTrial()
        tap(g, b[2])
        let data = try JSONEncoder().encode(g.snapshot)
        let r = NurikabeGame(saved: try JSONDecoder().decode(SavedGame.self, from: data))
        #expect(r.marks == g.marks)
        #expect(r.isTrying)
        #expect(r.tentativeCells == [b[2]])
        r.discardTrial()
        #expect(r.marks[b[2]] == .unknown)
        #expect(r.canRedo == false, "discard drops redo")
        r.undo()
        #expect(r.marks == r.puzzle.initialMarks)
    }

    @Test func aSaveFromBefore13StillOpens() throws {
        let g = game()
        tap(g, blanks(g)[0])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(g.snapshot)) as? [String: Any])
        for key in ["undo", "redo", "trial"] { json.removeValue(forKey: key) }
        let old = try JSONDecoder().decode(SavedGame.self, from: JSONSerialization.data(withJSONObject: json))
        let r = NurikabeGame(saved: old)
        #expect(r.marks == g.marks)
        #expect(!r.canUndo)
        #expect(!r.isTrying)
    }

    // MARK: 1.2 bugs

    /// On the Mac, keys reached `set` after the win and un-solved the board.
    @Test func aSolvedBoardTakesNoMoreMarks() {
        let g = game()
        solve(g)
        #expect(g.isSolved)
        let i = blanks(game())[0]
        g.set(i, to: g.marks[i] == .sea ? .land : .sea)
        #expect(g.isSolved)
    }

    /// A stroke the system cut off (no end event) is closed by the next one:
    /// it is its own undo step and the next tap cycles its own cell.
    @Test func anInterruptedStrokeIsClosedByTheNext() {
        let g = game()
        let b = blanks(g)
        g.beginStroke(at: b[0])          // no endStroke: cancelled
        g.beginStroke(at: b[1]); g.endStroke()
        #expect(g.marks[b[0]] == .sea)
        #expect(g.marks[b[1]] == .sea)
        g.undo()
        #expect(g.marks[b[1]] == .unknown)
        #expect(g.marks[b[0]] == .sea, "the cut-off stroke is a step of its own")
    }

    @Test func hasProgressOnlyAfterAMark() {
        let g = game(kind: .practice(.noPool))
        #expect(!g.hasProgress)
        tap(g, blanks(g)[0])
        #expect(g.hasProgress)
    }

    // MARK: Gates

    @Test func trialAndArchiveArePartOfTheUnlock() {
        #expect(!FeatureGate.isTrialAvailable(unlocked: false))
        #expect(FeatureGate.isTrialAvailable(unlocked: true))
        #expect(!FeatureGate.isDailyArchiveAvailable(unlocked: false))
        #expect(FeatureGate.isDailyArchiveAvailable(unlocked: true))
    }
}

/// 1.3: a save per daily day, and the archive's range.
@Suite("Daily saves and archive") @MainActor
struct DailySavesTests {
    private let defaults: UserDefaults

    init() throws {
        let suite = "daily-saves-\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
    }

    private func store() -> ProgressStore { ProgressStore(userDefaults: defaults) }

    private func daily(_ day: DayKey, elapsed: TimeInterval) -> SavedGame {
        let p = BakedPuzzles.puzzle(size: .seven)
        return SavedGame(kind: .daily(day), puzzle: p, grade: .steady, marks: p.initialMarks,
                         elapsed: elapsed, hintsUsed: 0)
    }

    @Test func eachDayKeepsItsOwnSave() {
        let s = store()
        let monday = DayKey(year: 2026, month: 11, day: 30)
        let tuesday = DayKey(year: 2026, month: 12, day: 1)
        s.saveGame(daily(monday, elapsed: 10))
        s.saveGame(daily(tuesday, elapsed: 20))
        #expect(store().savedDaily(for: monday)?.elapsed == 10)
        #expect(store().savedDaily(for: tuesday)?.elapsed == 20)
        s.recordSolve(kind: .daily(tuesday), grade: .steady, size: .seven, seconds: 99, hintsUsed: 0)
        #expect(store().savedDaily(for: tuesday) == nil)
        #expect(store().savedDaily(for: monday)?.elapsed == 10, "solving one day keeps another's board")
    }

    /// A 1.2 save sits in the single v1 slot and is still found.
    @Test func a12DailySaveIsStillFound() throws {
        let day = DayKey(year: 2026, month: 11, day: 30)
        defaults.set(try JSONEncoder().encode(daily(day, elapsed: 33)), forKey: "nurikabe.savedDaily.v1")
        #expect(store().savedDaily(for: day)?.elapsed == 33)
    }

    @Test func savesAreCapped() {
        let s = store()
        var day = DayKey(year: 2026, month: 11, day: 1)
        var days: [DayKey] = []
        for _ in 0..<(ProgressStore.dailySaveLimit + 2) {
            s.saveGame(daily(day, elapsed: 1)); days.append(day); day = day.next()
        }
        #expect(store().dailySaves.count == ProgressStore.dailySaveLimit)
        #expect(store().savedDaily(for: days[0]) == nil)
    }

    @Test func archiveListsPastDaysNewestFirst() {
        let today = DayKey(year: 2026, month: 9, day: 30)
        #expect(DailyArchive.days(before: today) == [DayKey(year: 2026, month: 9, day: 29),
                                                      DayKey(year: 2026, month: 9, day: 28),
                                                      DayKey(year: 2026, month: 9, day: 27)])
        #expect(DailyArchive.days(before: DailyArchive.firstDay).isEmpty)
        #expect(DailyArchive.days(before: DayKey(year: 2028, month: 1, day: 1)).count == 366)
    }
}
