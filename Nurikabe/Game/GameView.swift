import SwiftUI
#if !os(tvOS)
import StoreKit
#endif

/// The play screen: header, chart, hint card, toolbar, finish card.
struct GameView: View {
    @Bindable var game: NurikabeGame
    var title: String
    /// Called when the player asks for another board of the same kind.
    var onNext: (() -> Void)? = nil

    @Environment(ProgressStore.self) private var progress
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(PaywallPresenter.self) private var paywall
    @Environment(TodayClock.self) private var clock
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @State private var recorded = false
    #if !os(tvOS)
    @Environment(\.requestReview) private var requestReview
    #endif
    /// Set by a win that earned the rating request; asked once the finish
    /// card is left (`ReviewPrompt`).
    @State private var pendingReview = false
    @State private var solveRecord: ProgressStore.SolveRecord?
    /// The techniques the puzzle's solve uses, in ladder order (found once,
    /// off the main actor, when the board is finished).
    @State private var techniquesUsed: [Technique] = []
    /// The cell a stroke began on, for speaking what a VoiceOver double-tap
    /// did (it arrives as a one-cell stroke).
    @State private var strokeCell: Int?
    /// Closed islands and rule breaks when the stroke began, so its end can
    /// tell what the stroke changed (haptic, spoken result).
    @State private var strokeBefore: (Set<Int>, [Rules.Violation])?
    /// The win moment, started by the solving move. Nil on a board that was
    /// already solved when it opened: that one draws the settled look.
    @State private var flood: SeaFlood?
    /// The finish card waits for the flood (or a tap that skips it).
    @State private var cardShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GeometryReader { geo in
            // By the window's shape, never the device: an iPad in landscape,
            // an iPhone Duo's inner display turned sideways, a wide Split
            // View. One layout for every shape keeps the board, the card and
            // the tools the same views through a turn, an open or a fold.
            let wide = sizeClass == .regular && geo.size.width > geo.size.height
            let fold = DuoFold.active(in: geo)
            let roomy = sizeClass == .regular
            DuoGameLayout(sideBySide: wide, fold: fold,
                          boardCap: Metrics.isTelevision ? .infinity : (wide || fold != nil ? 900 : 760),
                          columnMax: Metrics.isTelevision ? 640 : 420,
                          margin: roomy ? 32 : 12,
                          stackMax: roomy ? 760 : .infinity) {
                header.duoRole(.header)
                board.duoRole(.board)
                panelArea(height: geo.size.height)
                    .duoRole(.panel)
                // The quiet card where there is room for it: beside the
                // board, or below the fold.
                if (wide || fold != nil) && !game.isSolved && !typeSize.isAccessibilitySize {
                    sessionCard.duoRole(.session)
                }
                if !game.isSolved {
                    toolbar(roomy: roomy).duoRole(.controls)
                }
            }
            .animation(Motion.chrome, value: wide)
            .animation(Motion.chrome, value: fold)
        }
        .padding(.vertical, 10)
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle(title)
        .inlineNavigationTitle()
        #if !os(tvOS)
        .toolbar {
            ToolbarItem(placement: .barTrailing) {
                Menu {
                    Button("Clear board", systemImage: "arrow.counterclockwise") { game.restart(); save() }
                        .disabled(game.isSolved)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .ornamentTint()
                .accessibilityLabel("More")
            }
        }
        #endif
        #if os(macOS)
        // The menu bar's Undo, Redo and Hint act on this game.
        .focusedSceneValue(\.boardActions, BoardActions(
            canUndo: game.canUndo, undo: { game.undo(); save() },
            canRedo: game.canRedo, redo: { game.redo(); save() },
            canHint: !game.isSolved, hint: askHint,
            canClear: !game.isSolved, clear: { game.restart(); save() },
            canTry: !game.isSolved && !game.isTrying, tryIdea: beginTrial,
            isTrying: game.isTrying, keepTrial: { game.keepTrial(); save() },
            discardTrial: { game.discardTrial(); save() }))
        #endif
        .onAppear {
            game.resumeClock()
            // A solved daily played again is a board already known: no
            // mastery from it (1.2 credited every replay).
            if case .daily(let day) = game.kind, progress.isDailySolved(day) {
                game.onCredit = nil
            } else {
                game.onCredit = { progress.credit($0) }
            }
            stageScreenshot()
        }
        .onDisappear { game.pauseClock(); save() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { game.resumeClock() } else { game.pauseClock(); save() }
        }
        #if os(macOS)
        // On the Mac the scene stays active behind other apps; the clock
        // follows the app instead (1.2 counted the time spent elsewhere).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            game.pauseClock(); save()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if scenePhase == .active { game.resumeClock() }
        }
        #endif
        .onChange(of: game.isSolved) { _, solved in
            if solved { finish() }
        }
        // While the sea floods in, a tap anywhere skips to the card.
        .overlay {
            if flood != nil && !cardShown {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { showCard() }
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: Pieces

    private var board: some View {
        BoardView(puzzle: game.puzzle, marks: game.marks, overlay: overlay,
                  satisfiedClues: satisfiedClues, interactive: !game.isSolved,
                  flood: flood ?? (game.isSolved ? .settled(marks: game.marks, size: game.puzzle.size) : nil),
                  tentative: game.tentativeCells,
                  onStroke: { event in
            switch event {
            case .begin(let i):
                strokeCell = i
                strokeBefore = (game.satisfiedClues, game.ruleBreaks)
                game.beginStroke(at: i)
                Haptics.mark()
            case .extend(let i):
                strokeCell = nil
                game.extendStroke(to: i)
            case .end:
                // The board before the stroke began. Read here, it already
                // held the stroke's marks, so no island ever "newly" closed.
                let before = strokeBefore ?? (game.satisfiedClues, game.ruleBreaks)
                strokeBefore = nil
                game.endStroke()
                save()
                moveHaptic(satisfiedBefore: before.0, breaksBefore: before.1)
                if let i = strokeCell, VoiceOver.isRunning {
                    announceMove(i, satisfiedBefore: before.0, breaksBefore: before.1)
                }
                strokeCell = nil
            }
        }, onCommand: { keyCommand($0) }, onSet: { i, mark in assistiveSet(i, to: mark) })
        .animation(Motion.mark, value: game.marks)
        // Every rung: each tap of Hint swaps the card's words in place.
        .onChange(of: game.hint) { _, hint in
            guard let hint, let text = spokenHintText(hint) else { return }
            BoardSpeech.announce(BoardSpeech.spokenHint(hint, text: text))
        }
    }

    /// A cell's accessibility action: set it directly, then say what changed.
    private func assistiveSet(_ i: Int, to mark: Mark) {
        let before = (game.satisfiedClues, game.ruleBreaks)
        game.set(i, to: mark)
        Haptics.mark()
        save()
        moveHaptic(satisfiedBefore: before.0, breaksBefore: before.1)
        announceMove(i, satisfiedBefore: before.0, breaksBefore: before.1)
    }

    /// After a move: a soft bump when an island closes, a warning when a rule
    /// newly breaks (only if rule breaks are shown). The win has its own.
    private func moveHaptic(satisfiedBefore: Set<Int>, breaksBefore: [Rules.Violation]) {
        guard !game.isSolved else { return }
        if progress.settings.showRuleBreaks, game.ruleBreaks.contains(where: { !breaksBefore.contains($0) }) {
            Haptics.warn()
        } else if !game.satisfiedClues.subtracting(satisfiedBefore).isEmpty {
            Haptics.islandClosed()
        }
    }

    private func announceMove(_ i: Int, satisfiedBefore: Set<Int>, breaksBefore: [Rules.Violation]) {
        let newBreak = progress.settings.showRuleBreaks
            ? game.ruleBreaks.first { !breaksBefore.contains($0) }.map(TechniqueContent.ruleBreak)
            : nil
        BoardSpeech.announce(BoardSpeech.moveResult(
            index: i, mark: game.marks[i], puzzle: game.puzzle,
            newlySatisfied: game.satisfiedClues.subtracting(satisfiedBefore), newBreak: newBreak))
    }

    /// The words the hint card shows, for speech.
    private func spokenHintText(_ hint: HintState) -> String? {
        switch hint {
        case .mistakes(let cells):
            let wrong = BoardSpeech.cells(cells.map { Cell(row: $0 / game.puzzle.size, col: $0 % game.puzzle.size) })
            return "\(TechniqueContent.mistakes(cells.count)) \(wrong)."
        case .noMistakes: return TechniqueContent.noMistakes
        case .nudge: return TechniqueContent.nudge
        case .technique(let step):
            return "\(TechniqueContent.name(step.technique)). \(TechniqueContent.rule(step.technique))"
        case .argument(let step):
            return "\(TechniqueContent.name(step.technique)). \(TechniqueContent.argument(step, puzzle: game.puzzle))"
        case .apply, .stuck: return TechniqueContent.stuck
        }
    }

    /// The panel, scrolling at accessibility sizes, where the hint and
    /// finish cards can be taller than the screen (or the column beside the
    /// board); scrolling them keeps the board and the tools in view.
    @ViewBuilder
    private func panelArea(height: CGFloat) -> some View {
        if typeSize.isAccessibilitySize {
            ScrollView { panel }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: height * 0.4)
        } else {
            panel
        }
    }

    /// What the game has to say: the finish card, a hint, or a broken rule.
    @ViewBuilder
    private var panel: some View {
        if game.isSolved {
            // A board opened already solved shows its card at once.
            if cardShown || flood == nil { finishCard.transition(.opacity) }
        } else {
            VStack(spacing: 10) {
                if game.isTrying { trialCard }
                if let hint = game.hint {
                    hintCard(hint)
                } else if let breakNote = ruleBreakNote {
                    note(breakNote, colour: Theme.errorText)
                }
            }
            .animation(Motion.chrome, value: game.isTrying)
        }
    }

    /// Shown while a trial is open: what pencil means, and the two ways out.
    private var trialCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Trying an idea", systemImage: "pencil")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
            Text("Marks you make now are in pencil. Follow the idea; if it runs aground, discard it and the chart is as it was.")
                .font(.footnote)
                .foregroundStyle(Theme.textSoft)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Discard") { game.discardTrial(); save() }
                    .buttonStyle(.bordered).tint(Theme.accent)
                    .accessibilityHint("Erases every pencil mark and puts the chart back")
                Spacer(minLength: 8)
                Button("Keep") { game.keepTrial(); save() }
                    .buttonStyle(.borderedProminent).tint(Theme.sea)
                    .accessibilityHint("The pencil marks become ordinary marks")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
        .onAppear {
            AccessibilityNotification.Announcement("Trying an idea. Marks you make now are in pencil until you keep or discard them.").post()
        }
    }

    /// Trial mode is part of the unlock; a free tap opens the paywall (a
    /// gated control is never disabled).
    private func beginTrial() {
        guard FeatureGate.isTrialAvailable(unlocked: entitlements.isUnlocked) else {
            paywall.present(.trialMode)
            return
        }
        game.beginTrial()
        save()
    }

    private var header: some View {
        HStack {
            Text(TechniqueContent.name(game.grade))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textSoft)
            Spacer()
            if progress.settings.showTimer {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Self.clock(game.elapsed(at: context.date)))
                        .numberFont(Metrics.headerNumber)
                        .foregroundStyle(Theme.textSoft)
                        .accessibilityLabel("Time \(Self.spoken(game.elapsed(at: context.date)))")
                }
            }
        }
        .padding(.horizontal, 20)
    }

    private func toolbar(roomy: Bool) -> some View {
        #if os(tvOS)
        // Two by two, labels beside the icons: four system buttons in a row
        // were wider than the column and wrapped their words.
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)],
                  spacing: 24) { tools(roomy: false) }
        #else
        // On a regular-width screen (iPad, an iPhone Duo open) the tools are
        // wide cards along the bottom edge, under both thumbs.
        HStack(spacing: roomy ? 12 : 28) { tools(roomy: roomy) }
            .padding(.horizontal, roomy ? 16 : 0)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        #endif
    }

    @ViewBuilder
    private func tools(roomy: Bool) -> some View {
        Group {
            toolButton("Undo", "arrow.uturn.backward", enabled: game.canUndo, roomy: roomy) { game.undo(); save() }
            toolButton("Redo", "arrow.uturn.forward", enabled: game.canRedo, roomy: roomy) { game.redo(); save() }
            if !game.isTrying {
                toolButton("Try", "pencil", enabled: !game.isSolved, roomy: roomy, action: beginTrial)
                    .accessibilityLabel("Try an idea")
                    .accessibilityHint("Marks you make next are in pencil, until you keep or discard them")
            }
            toolButton("Hint", "lightbulb", enabled: true, roomy: roomy, action: askHint)
                .accessibilityIdentifier("hintButton")
            #if os(tvOS)
            // The toolbar's More menu is not on a television (a toolbar is a
            // focus trap there), so Clear sits with the other tools.
            toolButton("Clear", "arrow.counterclockwise", enabled: !game.isSolved) {
                game.restart(); save()
            }
            #endif
        }
    }

    /// ⌘Z, ⇧⌘Z and ⇧⌘H from an iPad keyboard, under the same conditions as
    /// the buttons (and the Mac's menu items).
    private func keyCommand(_ key: BoardKey) -> Bool {
        switch key {
        case .undo:
            guard game.canUndo else { return false }
            game.undo(); save()
        case .redo:
            guard game.canRedo else { return false }
            game.redo(); save()
        case .hint:
            guard !game.isSolved else { return false }
            askHint()
        default:
            return false
        }
        return true
    }

    private func askHint() {
        game.advanceHint(policy: FeatureGate.hintPolicy(unlocked: entitlements.isUnlocked))
        save()
    }

    private func toolButton(_ label: String, _ symbol: String, enabled: Bool, roomy: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            #if os(tvOS)
            Label(label, systemImage: symbol)
                .frame(maxWidth: .infinity)
            #else
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3)
                Text(label).font(.caption)
            }
            .frame(minWidth: 56, minHeight: Metrics.minTarget)
            .frame(maxWidth: roomy ? .infinity : nil, minHeight: roomy ? 66 : nil)
            .background(roomy ? Theme.card : .clear, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
            #endif
        }
        .bareButton()
        .disabled(!enabled)
        // textSoft, not faded further: a disabled tool still has to be
        // readable (the audit measured 0.5 × textSoft at 2.3–3.1:1).
        .foregroundStyle(enabled ? Theme.text : ToolColour.disabled)
    }

    private func hintCard(_ hint: HintState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch hint {
            case .mistakes(let cells):
                Text(TechniqueContent.mistakes(cells.count))
                Button("Clear them") { game.clearWrongCells(); save() }
                    .font(.subheadline.weight(.semibold))
            case .noMistakes:
                Text(TechniqueContent.noMistakes)
                Button("See the full game") { paywall.present(.teachingHints) }
                    .font(.subheadline.weight(.semibold))
            case .nudge:
                Text(TechniqueContent.nudge)
                ladderFooter("\(InputVerb.press) Hint again to name the argument.")
            case .technique(let step):
                Text(TechniqueContent.name(step.technique)).font(.headline)
                Text(TechniqueContent.rule(step.technique))
                ladderFooter("\(InputVerb.press) Hint again to see it on the board.")
            case .argument(let step):
                Text(TechniqueContent.name(step.technique)).font(.headline)
                Text(TechniqueContent.argument(step, puzzle: game.puzzle))
                ladderFooter("\(InputVerb.press) Hint again to fill it in.")
            case .apply, .stuck:
                Text(TechniqueContent.stuck)
            }
        }
        .font(.callout)
        .foregroundStyle(Theme.text)
        // Grow rather than truncate at large text sizes.
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(alignment: .topTrailing) {
            Button { game.dismissHint() } label: {
                Image(systemName: "xmark").font(.caption.weight(.bold))
                    .frame(minWidth: Metrics.minTarget, minHeight: Metrics.minTarget)
                    .contentShape(Rectangle())
            }
            .bareButton()
            .escapeCloses()
            .foregroundStyle(Theme.textSoft)
            .accessibilityLabel("Close hint")
        }
        .padding(.horizontal, 16)
        .transition(.opacity)
    }

    /// The quiet card beside the board (or below a fold): the best time at
    /// this size and grade, today's chart, the next lesson on the path.
    private var sessionCard: some View {
        let best = progress.entry(size: game.size, grade: game.grade).bestSeconds
        let nextLesson = Technique.allCases.first { !progress.completedLessons.contains($0) }
        return VStack(spacing: 0) {
            sessionRow("Best \(TechniqueContent.name(game.size)) \(TechniqueContent.name(game.grade).lowercased())",
                       best.map { Self.clock($0) } ?? "none yet")
            Divider().overlay(Theme.textSoft.opacity(0.25))
            sessionRow("Today's chart", progress.isDailySolved(clock.today) ? "charted" : "open")
            if let nextLesson {
                Divider().overlay(Theme.textSoft.opacity(0.25))
                sessionRow("Next lesson", TechniqueContent.name(nextLesson))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.textSoft.opacity(0.3)))
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }

    private func sessionRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textSoft)
            Spacer(minLength: 12)
            Text(value).fontWeight(.semibold).foregroundStyle(Theme.text)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.vertical, 11)
    }

    private func ladderFooter(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Theme.textSoft)
    }

    private func note(_ text: String, colour: Color) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(colour)
            .padding(.horizontal, 20)
    }

    private var finishCard: some View {
        VStack(spacing: 12) {
            Text("Solved").font(Theme.heading).foregroundStyle(Theme.text)
            Text("\(Self.clock(game.elapsed(at: Date()))) · \(game.hintsUsed == 0 ? "no hints" : "\(game.hintsUsed) hint\(game.hintsUsed == 1 ? "" : "s")")")
                .numberFont(Metrics.isTelevision ? 26 : 16)
                .foregroundStyle(Theme.textSoft)
            if let line = recordLine {
                Label(line, systemImage: "rosette")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ochreText)
            }
            // No share sheet on Apple TV.
            #if !os(tvOS)
            if case .daily(let day) = game.kind {
                ShareLink(item: shareText(day)) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .font(.subheadline.weight(.semibold))
                .tint(Theme.accent)
                .accessibilityLabel("Share result")
            }
            #endif
            if !techniquesUsed.isEmpty {
                VStack(spacing: 8) {
                    Text("This board used").font(.caption).foregroundStyle(Theme.textSoft)
                    ChipFlow(spacing: 6) {
                        ForEach(techniquesUsed) { t in techniqueChip(t) }
                    }
                }
                .padding(.top, 2)
            }
            // Side by side normally; stacked at accessibility sizes, where
            // "Next board" was cut off.
            (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))) {
                if let onNext {
                    Button("Next board") { leaveWin(then: onNext) }
                        .buttonStyle(.borderedProminent).tint(Theme.sea)
                }
                Button("Done") { leaveWin { dismiss() } }.buttonStyle(.bordered).tint(Theme.accent)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 16)
        .accessibilityIdentifier("solvedCard")
    }

    /// PuzzleKit's family text: the day, the time on record (a replay
    /// shares the first solve's), the streak, the link. Nothing about the
    /// board itself, so it spoils nothing.
    private func shareText(_ day: DayKey) -> String {
        let time = progress.daily.time(for: day) ?? game.elapsed(at: Date())
        let streak = progress.daily.lastCompleted == day ? progress.daily.currentStreak : 0
        return DailyShare(game: "Just Nurikabe", day: day, timeText: Self.clock(time),
                          streak: streak, detail: "\(TechniqueContent.name(game.size)) \(TechniqueContent.name(game.grade))",
                          url: URL(string: "https://kaikunze.de/justnurikabe/"))
            .text()
    }

    private var recordLine: String? {
        guard let solveRecord else { return nil }
        let where_ = "\(TechniqueContent.name(game.size)) \(TechniqueContent.name(game.grade))"
        if solveRecord.isNewBest { return "New best for \(where_)" }
        if solveRecord.isFirst { return "Your first \(where_) board" }
        return nil
    }

    /// A technique the board used. Mastered in this very game → ochre with a
    /// seal. Opens the lesson, or the paywall when the lesson is locked.
    @ViewBuilder
    private func techniqueChip(_ t: Technique) -> some View {
        let justMastered = (game.creditsThisGame[t] ?? 0) > 0 && progress.isMastered(t)
            && progress.masteryCount(t) - (game.creditsThisGame[t] ?? 0) < MasteryRules.threshold
        let label = HStack(spacing: 4) {
            if justMastered { Image(systemName: "seal.fill") }
            Text(TechniqueContent.name(t))
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(Theme.text)
        .background(justMastered ? Theme.ochre : Theme.ground, in: Capsule())
        .frame(minHeight: Metrics.minTarget)
        .contentShape(Rectangle())
        if FeatureGate.isLessonAvailable(t, unlocked: entitlements.isUnlocked) {
            NavigationLink(value: Route.lesson(t)) { label }
                .buttonStyle(.tile)
                .accessibilityHint("Opens the lesson")
        } else {
            Button { paywall.present(.advancedLessons) } label: { label }
                .buttonStyle(.tile)
        }
    }

    // MARK: Derived

    private var overlay: BoardOverlay {
        var o = BoardOverlay()
        if progress.settings.showRuleBreaks { o.broken = brokenCells }
        switch game.hint {
        case .mistakes(let cells)?: o.errors = Set(cells)
        case .nudge(let step)?: o.region = cellSet(step.explanation.region)
        case .technique(let step)?: o.region = cellSet(step.explanation.region)
        case .argument(let step)?:
            o.region = cellSet(step.explanation.region)
            o.targets = cellSet(step.sea + step.land)
            if step.technique == .whatIf {
                o.errors = cellSet(step.explanation.contradiction)
                o.trial = step.explanation.trialCell.map { game.grid.index($0) }
            }
        default: break
        }
        return o
    }

    private func cellSet(_ cells: [Cell]) -> Set<Int> { Set(cells.map { game.grid.index($0) }) }

    private var brokenCells: Set<Int> {
        var out = Set<Int>()
        for v in game.ruleBreaks {
            switch v {
            case .twoClues(let g), .oversized(let g), .undersized(let g), .unnumbered(let g):
                out.formUnion(g)
            case .pool(let corner):
                out.formUnion(game.grid.pool(at: corner))
            case .clueShaded(let cell):
                out.insert(cell)
            case .seaSplit:
                break
            }
        }
        return out
    }

    private var ruleBreakNote: String? {
        guard progress.settings.showRuleBreaks, let first = game.ruleBreaks.first else { return nil }
        return TechniqueContent.ruleBreak(first)
    }

    private var satisfiedClues: Set<Int> { game.satisfiedClues }

    /// DEBUG screenshot scenes: climb the hint ladder to the drawn argument,
    /// or place the last cell to reach the finish card.
    private func stageScreenshot() {
        switch ScreenshotScene.current {
        case .hint?, .duo?:
            for _ in 0..<3 { game.advanceHint(policy: .full) }
        case .win?:
            // A beat after the screen settles, so the flood can be watched
            // (and recorded) before the card.
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if let last = game.marks.indices.first(where: { game.marks[$0] == .unknown }) {
                    game.set(last, to: game.puzzle.solution[last] ? .land : .sea)
                }
            }
        default:
            break
        }
    }

    // MARK: Persistence

    private func save() {
        guard !game.isSolved else { return }
        // PuzzleKit's rule: an untouched board never takes a slot. A random
        // board was saved when drawn, so its slot is its own already.
        if case .random = game.kind {} else if !game.hasProgress { return }
        progress.saveGame(game.snapshot)
    }

    private func finish() {
        guard !recorded else { return }
        recorded = true
        let sea = SeaFlood(marks: game.marks, size: game.puzzle.size, start: .now, reduceMotion: reduceMotion)
        flood = sea
        Task {
            try? await Task.sleep(for: .seconds(sea.duration))
            showCard()
        }
        solveRecord = progress.recordSolve(kind: game.kind, grade: game.grade, size: game.size,
                                           seconds: game.elapsed(at: Date()), hintsUsed: game.hintsUsed)
        #if !os(tvOS)
        if !ReviewPrompt.isSuppressed, ReviewPrompt.recordWin() { pendingReview = true }
        #endif
        let hints = game.hintsUsed == 0 ? "no hints" : "\(game.hintsUsed) hint\(game.hintsUsed == 1 ? "" : "s")"
        let spoken = "Solved in \(Self.spoken(game.elapsed(at: Date()))), \(hints)."
            + (recordLine.map { " \($0)." } ?? "")
        Task {
            // After the finish card appears, or its arrival cuts this off.
            try? await Task.sleep(for: .seconds(sea.duration + 0.8))
            BoardSpeech.announce(spoken)
        }
        let puzzle = game.puzzle
        Task {
            let used = await Task.detached(priority: .utility) { () -> [Technique] in
                var budget = 200_000
                let trace = LogicalSolver.solve(puzzle: puzzle, budget: &budget).trace
                return Set(trace.map(\.technique)).sorted()
            }.value
            techniquesUsed = used
        }
    }

    /// Leaves the finish card, then asks for a rating if this win earned it,
    /// so the system sheet never covers the solved chart.
    private func leaveWin(then action: () -> Void) {
        action()
        #if !os(tvOS)
        guard pendingReview else { return }
        pendingReview = false
        let ask = requestReview
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            ReviewPrompt.markAsked()
            ask()
        }
        #endif
    }

    /// The end of the win moment, by the clock or by a tap: the haptic, then
    /// the card. Runs once.
    private func showCard() {
        guard flood != nil, !cardShown else { return }
        Haptics.success()
        // A skip jumps the board to its settled look.
        flood?.start = .distantPast
        withAnimation(Motion.chrome) { cardShown = true }
    }

    /// "4 minutes 7 seconds". VoiceOver reads "4:07" as a time of day.
    static func spoken(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let (h, m, s) = (total / 3600, (total % 3600) / 60, total % 60)
        func unit(_ n: Int, _ name: String) -> String { "\(n) \(name)\(n == 1 ? "" : "s")" }
        if h > 0 { return [unit(h, "hour"), m > 0 ? unit(m, "minute") : nil].compactMap { $0 }.joined(separator: " ") }
        if m > 0 { return [unit(m, "minute"), s > 0 ? unit(s, "second") : nil].compactMap { $0 }.joined(separator: " ") }
        return unit(s, "second")
    }

    static func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }
}
