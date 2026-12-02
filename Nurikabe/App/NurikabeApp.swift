//
//  NurikabeApp.swift
//  Nurikabe
//

import SwiftUI

@main
struct NurikabeApp: App {
    @State private var progress: ProgressStore
    @State private var entitlements: EntitlementStore
    @State private var paywall: PaywallPresenter
    @State private var cache: PuzzleCache
    /// Today's day key for every screen, kept current across midnight.
    @State private var clock = TodayClock()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        // UI tests launch with -uiTestResetState for a clean slate. DEBUG-only:
        // a release build must not carry a switch that wipes a player's data.
        if ProcessInfo.processInfo.arguments.contains("-uiTestResetState") {
            UserDefaults.standard.removePersistentDomain(
                forName: Bundle.main.bundleIdentifier ?? "de.kaikunze.nurikabe")
        }
        #endif
        let progress = ProgressStore()
        #if DEBUG
        // Screenshots and design reviews: a player partway along the path,
        // with a game in progress and a short daily streak.
        if ProcessInfo.processInfo.arguments.contains("-NurikabeSeedMidPath") {
            for rule in RuleStep.allCases { progress.completeRule(rule) }
            progress.completeLesson(.oneClue)
            progress.completeLesson(.twoClues)
            let puzzle = BakedPuzzles.puzzle(size: .seven)
            progress.saveGame(SavedGame(kind: .random(size: .seven, tier: .sharp), puzzle: puzzle,
                                        grade: .sharp, marks: puzzle.initialMarks, elapsed: 312, hintsUsed: 1))
            // Oldest first (see ScreenshotScene).
            let yesterday = DayKey(date: .now).previous()
            for back in (0..<3).reversed() {
                progress.recordSolve(kind: .daily(yesterday.adding(days: -back)), grade: .steady,
                                     size: .seven, seconds: 240, hintsUsed: 0)
            }
        }
        #endif
        #if DEBUG
        ScreenshotScene.current?.seed(progress)
        #endif
        _progress = State(initialValue: progress)
        _entitlements = State(initialValue: Self.makeEntitlementStore())
        _paywall = State(initialValue: PaywallPresenter())
        _cache = State(initialValue: PuzzleCache())
        Haptics.enabled = progress.settings.hapticsEnabled
        ReviewPrompt.registerLaunch()
    }

    /// Screenshot runs need the paid screens. `#if DEBUG` on purpose: a launch
    /// argument that grants the unlock must not exist in the shipped binary
    /// (ReleaseBuildTests checks the flag is read inside the guard).
    private static func makeEntitlementStore() -> EntitlementStore {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(Self.screenshotUnlockFlag)
            || ScreenshotScene.current != nil {
            return EntitlementStore(source: PreviewEntitlementSource(owned: true))
        }
        #endif
        return EntitlementStore()
    }

    #if DEBUG
    /// Inside the guard too, so the string never reaches the shipped binary.
    static let screenshotUnlockFlag = "-NurikabeScreenshotUnlock"
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(progress)
                .environment(entitlements)
                .environment(paywall)
                .environment(cache)
                .environment(clock)
                // Not on Apple TV: system dialogs there draw the focused
                // button on a white plate, and accent text on it is unreadable.
                #if !os(tvOS)
                .tint(Theme.accent)
                #endif
                #if os(macOS)
                .frame(minWidth: 720, minHeight: 620)
                #endif
        }
        #if os(macOS)
        // A window on a desk: wide enough for the board beside its hint and
        // tools (the iPad landscape layout), and the menu bar plays.
        .defaultSize(width: 1100, height: 820)
        .commands { GameCommands() }
        #elseif os(visionOS)
        // Wide, so the board sits beside the talk instead of under it.
        .defaultSize(width: 1180, height: 860)
        #endif
        // No day-change notification reaches a suspended app, so a phone
        // unlocked the next morning would still be on yesterday.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { clock.refresh() }
        }
    }
}
