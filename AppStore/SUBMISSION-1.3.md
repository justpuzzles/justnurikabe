# Just Nurikabe 1.3 (build 7): iOS, Mac, Apple TV, Vision Pro

Branch `release-1.3` (local): `keyboard-ipad` (which holds `duo`) + `multiplatform` + the 1.3
work. Tag `pre-1.3-release` marks the keyboard commit it started from.

## What's in it
- Pencil marks (trial mode, 仮置き; paid): Try among the tools; pencilled sea is hatched, a
  pencilled dot is a ring; Keep / Discard in a card; Mac Game menu ⌘T / ⌘Return / ⌘Delete.
- Past dailies (paid): "Past dailies" row on Home; today's daily stays free.
- Review prompt after the finish card (5 wins, 3 days, once per version; not on tvOS).
- iPhone Duo layout and screenshots, iPad hardware keyboard (from `duo`, `keyboard-ipad`).
- Saves keep undo/redo (last 60) and an open trial; a save per daily day (`nurikabe.dailySaves.v2`,
  the v1 slot still written and read as fallback).
- Fixes (audit 2026-12-03): a solved board takes no more marks (Mac keys could unsolve it and the
  solve counted twice); an interrupted stroke is closed (GestureState + settle on begin); Mac
  clock pauses in the background; a replayed solved daily earns no mastery; untouched practice
  and daily boards never take a slot.

## Listing
- Descriptions x4 (pulled from ASC into `metadata/description-{mac,tv,vision}.txt`): pencil +
  past-dailies paragraph, the free hint stated honestly, purchase line updated.
- Keywords: drop island/sea/paint (subtitle), numbers, pen, paper, grid, brain; add logic
  puzzle, brain training, japanese, offline, pencil.
- What's New x3 (Vision Pro takes none: its first release). Review addendum with only that
  platform's purchase steps. `Tools/ListingCheck/sentence_diff.py` passes.
- iPhone set: `02b-light-trial.png` second; the set was full, so `10-dark-win` came out.
- Vision Pro's unsent 1.2 version was renamed 1.3.
- URLs stay on kaikunze.de (justpuzzles.app/nurikabe/privacy/ is 404).

## Open
- `AccessibilityAuditTests.testWin`: one unattributed contrast report on the finish screen.
  It fails the same way on `pre-1.3-release`, so it predates 1.3; not suppressed. Needs a
  measurement from a screenshot (board numerals after the flood are the likely source).
- Restore can say "no purchase" while an older refresh is still running (audit, low).

## Steps
1. `build/archive-1.3-7.sh` (gitignored; key from credentials.txt).
2. `python3 AppStore/stage-1.3.py create text`, `duo_record.py nurikabe`, `stage-1.3.py shots attach gate status`.
3. Kai: keyboard on a real iPad; pencil on Mac and Apple TV; Vision's web-only high-motion
   answer if the gate asks; "submit Nurikabe".
4. After release: merge `release-1.3` into `main`, push to origin (justpuzzles).

## State (2026-12-03)

Build 1.3 (7) uploaded on all four, VALID, attached. Texts, Duo set and the trial shot staged.

| Platform | Version | Draft | Gate |
|---|---|---|---|
| iOS | bfedd6df-a154-4924-ac03-dd36c700b3ce | 97f143c4-0d11-48b1-a771-701015868f7d | passed |
| Mac | 03f6e86e-58f0-49a6-a94d-0949695d18eb | e020ffdb-832e-46cd-b264-ae7afe7cd64f | passed |
| TV | c0a9ff2b-2a4c-477c-b649-038680ad90e9 | 8177a3e0-6fb8-4498-83d5-99e927c781db | passed |
| Vision | a6c5a38a-4f8d-407b-b12c-b52dc133fe6e | 86e30c0c-5b77-4b7c-b010-f204c9d51ab6 (empty) | refused: hasHighMotionLabel |

Vision Pro needs the high-motion question answered on the App Store Connect website (the API
cannot set it); then `stage-1.3.py gate` adds the version to its draft.

Tests: 130 unit tests on iPhone and iPad 18.5; on iPad the keyboard UI test and 9 of 10
accessibility audits (testWin: see Open); engine harness 8540 checks; Mac, tvOS, visionOS build.
Seen in the simulator: pencil marks light and dark, the archive. Not seen: pencil on Mac and
Apple TV by hand; the keyboard on a real iPad.

## 2026-12-03: submitted

iOS, Mac and Apple TV drafts submitted (WAITING_FOR_REVIEW; release after approval).
Vision Pro stays PREPARE_FOR_SUBMISSION: answer the high-motion question on the
website, then `stage-1.3.py gate` and submit draft 86e30c0c.
