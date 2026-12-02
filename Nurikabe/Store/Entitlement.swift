import Foundation

/// What the one-time unlock buys. Used to give the paywall contextual copy.
nonisolated enum PaidFeature: String, CaseIterable, Sendable, Identifiable {
    case advancedLessons
    case largeBoards
    case teachingHints
    case trialMode
    case dailyArchive

    var id: String { rawValue }

    // Every sentence here is Nurikabe's own. The siblings share this type;
    // they must never share a sentence (Shikaku's 4.3(a) rejection was fed
    // by paywalls that read alike).
    var headline: String {
        switch self {
        case .advancedLessons: "The deep water"
        case .largeBoards: "Ten by ten"
        case .teachingHints: "Hints that explain"
        case .trialMode: "Mark it in pencil"
        case .dailyArchive: "Every past daily"
        }
    }

    var pitch: String {
        switch self {
        case .advancedLessons:
            "The last four lessons: Only Way Out, The Sea Must Connect, Common Ground and What If. Hard boards depend on them."
        case .largeBoards:
            "The 10×10 board, where more islands are in play at once and deductions run in longer chains."
        case .teachingHints:
            "During a game, the hint names the argument and draws it on your board, instead of only pointing out a mistake."
        case .trialMode:
            "Unsure whether a cell is sea? Try it in pencil and follow where it leads. Keep the marks if the chart holds, or erase every pencil mark at once if it runs aground."
        case .dailyArchive:
            "Every daily since Just Nurikabe began, each with the technique it is graded for and your time beside the ones you solved."
        }
    }
}

/// What the hint button may do in a game. Lessons always explain in full.
nonisolated enum HintPolicy: Sendable, Equatable {
    /// Free tier: points out wrong cells, nothing more.
    case errorsOnly
    /// The whole ladder: nudge, technique, argument, apply.
    case full
}

/// Every gating decision, as pure functions taking `unlocked:` explicitly —
/// never read a store from a view. Pinned by FeatureGateTests without
/// touching StoreKit.
nonisolated enum FeatureGate {

    /// Free: the rules chapter and the first five technique lessons — enough
    /// to solve every gentle board without help.
    static let freeLessonCeiling: Technique = .unreachable

    static func isLessonAvailable(_ technique: Technique, unlocked: Bool) -> Bool {
        unlocked || technique <= freeLessonCeiling
    }

    /// The rules chapter is never gated: nobody should pay to learn the game.
    static func isRuleAvailable(_ rule: RuleStep, unlocked: Bool) -> Bool { true }

    static func isBoardSizeAvailable(_ size: BoardSize, unlocked: Bool) -> Bool {
        unlocked || size != .ten
    }

    /// Difficulty is never gated: gating it punishes the players most likely
    /// to buy (the family's rule since Kakuro).
    static func isDifficultyAvailable(_ difficulty: Difficulty, unlocked: Bool) -> Bool { true }

    /// Practice boards follow their lesson.
    static func isPracticeAvailable(_ technique: Technique, unlocked: Bool) -> Bool {
        isLessonAvailable(technique, unlocked: unlocked)
    }

    static func hintPolicy(unlocked: Bool) -> HintPolicy {
        unlocked ? .full : .errorsOnly
    }

    /// Pencil marks (trial mode, 1.3). Every board is solvable without one,
    /// so the free game never needs it.
    static func isTrialAvailable(unlocked: Bool) -> Bool { unlocked }

    /// Past dailies (1.3). Today's daily stays free.
    static func isDailyArchiveAvailable(unlocked: Bool) -> Bool { unlocked }
}
