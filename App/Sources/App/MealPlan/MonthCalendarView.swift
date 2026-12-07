import SwiftUI

/// A reusable month grid: prev/next navigation, a weekday header, and
/// tappable day cells. `markedDates` (normalized to start-of-day, same as
/// `MealPlanDay.date`) get a small dot under the day number — used by
/// `MealPlanView` to show which days already have a plan.
struct MonthCalendarView: View {
    @Binding var displayedMonth: Date
    let markedDates: Set<Date>
    var mealCounts: [Date: Int] = [:]
    let onSelect: (Date) -> Void

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    changeMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous Month")
                Spacer()
                Text(monthTitle)
                    .font(.headline)
                Spacer()
                Button {
                    changeMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next Month")
            }

            HStack {
                ForEach(weekdaySymbols, id: \.self) { symbol in
                    Text(symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7), spacing: 8) {
                ForEach(Array(gridDates.enumerated()), id: \.offset) { _, date in
                    if let date {
                        CalendarDayCell(
                            date: date,
                            isToday: calendar.isDateInToday(date),
                            isMarked: markedDates.contains(calendar.startOfDay(for: date)),
                            mealCount: mealCounts[calendar.startOfDay(for: date)] ?? 0
                        ) {
                            onSelect(date)
                        }
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
            }
        }
    }

    private var monthTitle: String {
        displayedMonth.formatted(.dateTime.month(.wide).year())
    }

    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let startIndex = calendar.firstWeekday - 1
        return Array(symbols[startIndex...] + symbols[..<startIndex])
    }

    /// Leading `nil`s pad the first week out to the grid's 7 columns so day
    /// 1 lands under its correct weekday rather than always starting in
    /// column one.
    private var gridDates: [Date?] {
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: displayedMonth)),
              let dayCount = calendar.range(of: .day, in: .month, for: monthStart)?.count
        else { return [] }

        let firstWeekday = calendar.component(.weekday, from: monthStart)
        let leadingBlanks = (firstWeekday - calendar.firstWeekday + 7) % 7

        var dates: [Date?] = Array(repeating: nil, count: leadingBlanks)
        dates += (0..<dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: monthStart) }
        return dates
    }

    private func changeMonth(by value: Int) {
        if let newMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) {
            displayedMonth = newMonth
        }
    }
}

#Preview {
    @Previewable @State var month = Date()
    return MonthCalendarView(displayedMonth: $month, markedDates: [Calendar.current.startOfDay(for: Date())]) { _ in }
        .padding()
}
