import SwiftUI

/// Which past days the archive offers (1.3). Apart from the view so the range
/// is tested without a calendar.
nonisolated enum DailyArchive {
    /// The day Just Nurikabe 1.0 went live. Any day can be generated, but a
    /// chart from before the app existed was never anybody's daily.
    static let firstDay = DayKey(year: 2026, month: 9, day: 27)

    /// Newest first, today excluded (Home carries it), at most a year.
    static func days(before today: DayKey, limit: Int = 366) -> [DayKey] {
        var days: [DayKey] = []
        var day = today.previous()
        while !(day < firstDay) && days.count < limit {
            days.append(day)
            day = day.previous()
        }
        return days
    }
}

/// Every past daily, with the time for the ones already solved. The list is
/// open to everyone, since the times in it are the player's own; playing a
/// past chart is part of the unlock, and a locked row stays tappable and
/// opens the paywall.
struct DailyArchiveView: View {
    @Binding var path: [Route]
    @Environment(ProgressStore.self) private var progress
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(PaywallPresenter.self) private var paywall
    @Environment(TodayClock.self) private var clock

    var body: some View {
        let days = DailyArchive.days(before: clock.today)
        List {
            if days.isEmpty {
                Text("The first past daily appears here tomorrow.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSoft)
                    .readableRow()
            }
            ForEach(days, id: \.self) { day in
                row(day)
            }
        }
        .navigationTitle("Past dailies")
        .inlineNavigationTitle()
        .groundListBackground()
    }

    private var isOpen: Bool {
        FeatureGate.isDailyArchiveAvailable(unlocked: entitlements.isUnlocked)
    }

    private func row(_ day: DayKey) -> some View {
        let tier = DailySeed.tier(for: day)
        let time = progress.daily.time(for: day)
        let begun = time == nil && progress.savedDaily(for: day) != nil
        return Button {
            if isOpen {
                path.append(.play(.daily(day)))
            } else {
                paywall.present(.dailyArchive)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.longDate(day))
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.text)
                    Text("7×7 · \(TechniqueContent.name(tier))")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSoft)
                }
                Spacer(minLength: 8)
                if let time {
                    Text(GameView.clock(time))
                        .numberFont(Metrics.scaled(15))
                        .foregroundStyle(Theme.textSoft)
                } else if begun {
                    Text("Begun").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                Image(systemName: isOpen ? "chevron.right" : "lock")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSoft)
            }
            .frame(minHeight: Metrics.minTarget)
            .contentShape(Rectangle())
        }
        .listRowButton()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(day, tier: tier, time: time, begun: begun))
        .accessibilityHint(isOpen ? "" : "Part of the full game")
        .accessibilityAddTraits(.isButton)
    }

    /// "Tue, Nov 8" in the player's locale.
    static func longDate(_ day: DayKey) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)
        guard let date = calendar.date(from: parts) else { return day.description }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    private func spoken(_ day: DayKey, tier: Difficulty, time: TimeInterval?, begun: Bool) -> String {
        let base = "\(Self.longDate(day)), \(TechniqueContent.name(tier))"
        if let time { return "\(base), solved in \(GameView.spoken(time))" }
        return begun ? "\(base), begun" : base
    }
}
