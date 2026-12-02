# Engineering notes — Just Nurikabe

Harness: `swiftc -O -o /tmp/nurikabe-enginecheck Nurikabe/Engine/*.swift "$(Tools/puzzlekit-sources.sh)"/*.swift Tools/EngineCheck/*.swift && /tmp/nurikabe-enginecheck`
(`NURIKABE_CORPUS=n`, `NURIKABE_CALIBRATE=1`, `NURIKABE_BAKE=1`, `NURIKABE_LESSONS=1`).

## What the harness proves on every run

- Every step of every trace in the generation corpus agrees with the board's known
  solution (soundness of all nine techniques, tested rather than argued).
- `BacktrackingSolver` agrees with a naive row-major enumerator on every 5×5 board.
- Baked fallbacks and every lesson position: valid, unique, solvable; lesson
  positions lowest-first (technique) or rule-decides-the-blanks (rules).
- Every technique appears in generated traces; generation is deterministic per seed.

## Generation (measured 2026-09-27)

Pipeline: random layout → **uniqueness repair** → **1-folding** → solve once with
the whole ladder → grade.

- **Random layouts are almost never unique** (0/20 at 10×10). Repair asks the
  backtracker for a rival solution and rules it out: move a clue onto a cell of its
  island that the rival leaves as sea (always possible — equal land totals mean the
  rival pays for its extra land with sea inside one of our islands), and every third
  round reshape instead (grow an island into rival land, or carve a 1, capped at 3).
- **Uniqueness comes from scattered 1-islands**, structurally. Every attempt to
  suppress 1s during layout (joining pools to islands, smallest-first growth, small
  size caps) collapsed 10×10 yield to ≤ 1/26 and made proofs cost ~65k nodes each.
  So 1s are removed *after* uniqueness instead: `dropOnes` bridges a 1 into its
  neighbouring island through one sea cell (the island grows by 2) and keeps the
  change only if the board stays unique. Deleting a 1 outright almost always makes a
  pool (a 1 is walled by sea). Two passes: 1s share 50% → ~31–39%.
- **Reachability pruning** in the backtracker cut 10×10 proofs ~10× (8k → ~800 nodes).
- Solve once with the whole ladder, grade, keep the nearest grade; 5×5/7×7 hit every
  tier, 10×10 hits sharp+ (it almost never grades gentle/steady, so it doesn't offer
  them — `BoardSize.tiers`). Averages: 5×5 0.03 s, 7×7 0.7 s, 10×10 ~1 s.

## Grading

`Difficulty.techniqueCeiling`: gentle ≤ T6, steady ≤ T7, sharp ≤ T8, deep/severe
need T9 and are split by score. Nothing solves with T1–T4 alone. Thresholds in
`DifficultyRater.thresholds` sit just above each lower floor's p90; recalibrate
with `NURIKABE_CALIBRATE=1` after any change.

## Traps found while building the app

- An engine type named `Group` shadows SwiftUI's `Group` everywhere the engine is
  imported → renamed `CellGroup`.
- A nested enum inside a `View` is MainActor-isolated under default isolation, so a
  `nonisolated` `Route` can't hold it → `PlaySource` is top-level.
- `path.removeLast(); path.append(next)` with the same destination type reuses the
  old view's @State unless the destination has `.id(value)`.
- idb's accessibility tree does not see into sheets; tap sheet controls by
  coordinate. Toolbar buttons are safer than form buttons in `.medium` sheets.
- `simctl launch` does not apply the scheme's StoreKit configuration, so the
  paywall shows no price there; that is expected.
- The icon script must be compiled, not interpreted, and draw into an opaque
  `noneSkipLast` CGContext (AppKit refuses a no-alpha bitmap context).

## Known limits (v1.0)

- VoiceOver: the board is a summary plus one synthetic element per cell
  (`accessibilityChildren`), each a button that cycles the mark. idb's
  `describe-all` does not list them; `describe-point` does.
- iPhone only, portrait.
- 1s remain about a third of clues on 7×7/10×10.

## iPhone Duo (1.3, branch `duo`, 2026-11-21)

- **Layout by the window's shape, never the device or orientation.** `Game/DuoLayout.swift`
  is one custom `Layout` (`DuoGameLayout`) for every shape: stacked (header, board, then
  the panel and the tools docked to the bottom edge), side by side when the window is
  regular width and wider than tall (board leading, a column with header, panel, session
  card and the tools at the bottom), and split around an active fold (tabletop: board
  above, everything else below; book: board leading, column trailing). Children are tagged
  with `.duoRole(_)`. One layout instead of an HStack/VStack switch keeps the board and the
  panel the same views through a turn, an open, a close or a fold, so a gesture in
  progress, the hint and every `@State` survive; nothing that matters lives in a branch.
- **The fold** comes from iOS 27.1's `GeometryProxy.reservedRegions(kind: .division)`
  (active regions only; it is zero-width and inactive while flat), behind
  `#if os(iOS)` + `if #available(iOS 27.1, *)` in `DuoFold.active(in:)`. The Mac, TV and
  Vision SDKs here are 27.0 and lack the API. Older systems get no fold and the same
  layouts. `ArrangementView` was not used: the custom layout already places the board in
  the right region from the reported frame, and it is what keeps the board's identity
  across shapes. DEBUG: `-DuoFold tabletop|book` fakes a 34pt fold at Apple's position.
- **Measured on the iPhone Duo simulator (iOS 27.1):** a portrait-only iPhone app gets a
  real 951 × 669 landscape window on the inner display (regular × regular) and 669 × 951 in
  portrait; the outer display is 466 × 678 compact. A partial fold (~100°) reports an active
  division region about where the mockups put it. Pose the simulator with
  `../../studio/duo/tools/duo-pose.sh <udid> close|portrait|landscape|tabletop|book`
  (Device Hub opens no window from the command line); shoot the inner display with
  `simctl io <udid> screenshot --display=LCD-1`, the outer with `--display=LCD`.
- Screenshots: `python3 AppStore/capture_screenshots.py --duo <udid>` writes
  `AppStore/screenshots/duo-upload/` (numbered in display order; light + dark) through
  `studio/duo/tools/duo_capture.py`.
- Trap: a project type called `Layout` (Shikaku's spacing tokens) shadows SwiftUI's
  protocol, so the layout conforms to `SwiftUI.Layout` and takes `LayoutSubviews`.
- Nurikabe: the session card (best time at this size and grade, today's chart, next
  lesson) shows beside the board or below a fold, never at accessibility sizes. Tools are
  66pt cards on regular width. The board cap is 760 stacked, 900 side by side. The hint
  panel scrolls at accessibility sizes in every arrangement. Scene `duo` = the hint scene
  on a 10×10.

## Hardware keys on iPhone and iPad (branch `keyboard-ipad`, 2026-11-28)

The Mac has had board keys since the multiplatform work (`BoardKeyMonitor`, an
`NSEvent` monitor). The iPad had none. `boardKeys(enabled:)` (was
`macBoardKeys`) now adds a first-responder `BoardKeyCatcherView` on iOS that
reads `pressesBegan`, maps each key to the Mac key code and goes through the
same tested `BoardKey.from(keyCode:)`. It re-claims first responder on scene
activation, window-key and `GCKeyboardDidConnect`, stands down under a sheet,
and only an interactive board holds it (`enabled`). The cursor, its ring and
the pointer hover ring are compiled for iOS too. ⌘Z, ⇧⌘Z and ⇧⌘H, which the
Mac's menu bar owns, come to the board on iOS as `BoardKey.undo`, `.redo` and
`.hint`; the game screen decides what they do (`onCommand`).
SwiftUI focus (`.focusable()` + `.onKeyPress`) is not an option: Just Kakuro's
iPad dropped every key with it, and no simulator showed it. Tests:
`iPadKeyboardTests` (mapping), `KeyboardUITests` (keys and ⌘Z in a running
app; XCUITest on iOS cannot send Escape or Backspace). Check on a real iPad.
