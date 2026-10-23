import SwiftUI
import SwiftData

/// Tapping the streak chip on Home: the streak, this week, a month calendar of birding days and the numbers behind them.
/// A native sheet: drag down or tap Done.
struct StreakView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var days: [SightingDay]
    @Query private var life: [LifeEntry]
    @State private var monthOffset = 0

    static let goals = [3, 7, 14, 30, 50, 100, 200, 365]
    private var set: Set<String> { Set(days.map(\.day)) }
    private var streak: Int { LifeList.streak(days) }
    private var atRisk: Bool { LifeList.atRisk(days) }

    /// The longest run of consecutive days ever.
    private var best: Int {
        let dates = days.compactMap { Self.date($0.day) }.sorted()
        var best = 0, run = 0, prev: Date?
        for d in dates {
            run = prev.map { Calendar.current.dateComponents([.day], from: $0, to: d).day == 1 } == true ? run + 1 : 1
            best = max(best, run); prev = d
        }
        return best
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    week
                    stats
                    calendar
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .background(Color.baBg)
            .navigationTitle("Streak")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { Haptics.tap(); dismiss() }.foregroundStyle(Color.gold) } }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }

    // MARK: the streak

    private var header: some View {
        let next = Self.goals.first { $0 > streak } ?? streak + 100
        let prev = Self.goals.last { $0 <= streak } ?? 0
        return VStack(spacing: 10) {
            ZStack {
                ProgressRing(progress: Double(streak - prev) / Double(max(1, next - prev)), lineWidth: 12) {
                    VStack(spacing: -4) {
                        Image(systemName: "sun.horizon.fill").font(.system(size: 24, weight: .semibold)).foregroundStyle(LinearGradient.gold).frame(height: 30)
                        Text("\(streak)").font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(Color.baInk)
                        Text(streak == 1 ? "day" : "days").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baMuted)
                    }
                }
            }
            .frame(width: 190, height: 190)
            .padding(.top, 10)
            Text(streak == 0 ? "Log a bird to start a streak." : atRisk ? "Log a bird today to keep it going." : "Today’s bird is logged.")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(atRisk ? Color.gold : Color.baInk)
            Text("Next goal: \(next) days").font(.system(size: 14)).foregroundStyle(Color.baMuted)
        }
    }

    // MARK: this week

    private var week: some View {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .weekOfYear, for: .now)!.start
        return HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let on = set.contains(DayKey.of(d)), today = cal.isDateInToday(d), future = d > .now && !today
                VStack(spacing: 8) {
                    Text(d.formatted(.dateTime.weekday(.narrow))).font(.system(size: 12, weight: .semibold)).foregroundStyle(today ? Color.gold : Color.baMuted)
                    ZStack {
                        Circle().fill(on ? AnyShapeStyle(LinearGradient.gold) : AnyShapeStyle(Color.white.opacity(future ? 0.03 : 0.08)))
                        if on { Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Color.goldInk) }
                        if today && !on { Circle().strokeBorder(Color.gold, lineWidth: 1.5) }
                    }
                    .frame(width: 34, height: 34)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: numbers

    private var stats: some View {
        let cal = Calendar.current
        let thisMonth = life.filter { Self.date($0.first).map { cal.isDate($0, equalTo: .now, toGranularity: .month) } ?? false }.count
        let thisYear = life.filter { Self.date($0.first).map { cal.isDate($0, equalTo: .now, toGranularity: .year) } ?? false }.count
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            stat("\(best)", best == 1 ? "day, best streak" : "days, best streak", "trophy.fill")
            stat("\(days.count)", days.count == 1 ? "day birding" : "days birding", "calendar")
            stat("\(thisMonth)", "new this month", "sparkles")
            stat("\(thisYear)", "new this year", "bird.fill")
        }
    }

    private func stat(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold)
            Text(value).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(Color.baInk)
            Text(label).font(.system(size: 13)).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: month calendar

    private var calendar: some View {
        let cal = Calendar.current
        let month = cal.date(byAdding: .month, value: monthOffset, to: cal.dateInterval(of: .month, for: .now)!.start)!
        let count = cal.range(of: .day, in: .month, for: month)!.count
        let lead = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let birded = (0..<count).filter { set.contains(DayKey.of(cal.date(byAdding: .day, value: $0, to: month)!)) }.count
        return VStack(spacing: 12) {
            HStack {
                Button { Haptics.tap(); monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
                Spacer()
                VStack(spacing: 1) {
                    Text(month.formatted(.dateTime.month(.wide).year())).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text("\(birded) day\(birded == 1 ? "" : "s") birding").font(.system(size: 12)).foregroundStyle(Color.baMuted)
                }
                Spacer()
                Button { Haptics.tap(); monthOffset += 1 } label: { Image(systemName: "chevron.right") }.disabled(monthOffset >= 0).opacity(monthOffset >= 0 ? 0.3 : 1)
            }
            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    Text(cal.veryShortWeekdaySymbols[(i + cal.firstWeekday - 1) % 7]).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.baMuted)
                }
                ForEach(0..<(lead + count), id: \.self) { i in
                    if i < lead { Color.clear.frame(height: 34) } else {
                        let d = cal.date(byAdding: .day, value: i - lead, to: month)!
                        let on = set.contains(DayKey.of(d)), today = cal.isDateInToday(d)
                        Text("\(i - lead + 1)")
                            .font(.system(size: 14, weight: on ? .bold : .regular)).monospacedDigit()
                            .foregroundStyle(on ? Color.goldInk : d > .now ? Color.baMuted.opacity(0.4) : Color.baInk)
                            .frame(width: 34, height: 34)
                            .background { if on { Circle().fill(LinearGradient.gold) } }
                            .overlay { if today && !on { Circle().strokeBorder(Color.gold, lineWidth: 1.5) } }
                    }
                }
            }
        }
        .padding(16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .gesture(DragGesture(minimumDistance: 30).onEnded { g in   // swipe between months
            if g.translation.width < -50 && monthOffset < 0 { Haptics.tap(); monthOffset += 1 }
            if g.translation.width > 50 { Haptics.tap(); monthOffset -= 1 }
        })
    }

    static func date(_ key: String) -> Date? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: key) }
}
