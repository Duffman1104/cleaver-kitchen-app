import SwiftUI

/// A single week's row of days, for people who plan Sunday-to-Sunday
/// rather than by a specific date — an alternative to `MonthCalendarView`,
/// same day-cell styling (via `CalendarDayCell`) and tap behavior.
/// `anchorDate` is a two-way binding rather than a separate "displayed
/// week" state: it's `MealPlanView`'s `selectedDate`, so paging to a new
/// week here also moves the selected-day card below, and tapping a day
/// both selects it and (per `MealPlanView.selectDay`) opens the builder if
/// that day has nothing planned yet.
struct WeekCalendarView: View {
    @Binding var anchorDate: Date
    let markedDates: Set<Date>
    var mealCounts: [Date: Int] = [:]
    let onSelect: (Date) -> Void

    private let calendar = Calendar.current

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button {
                    changeWeek(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                }
                .accessibilityLabel("Previous Week")
                Spacer()
                Text(weekRangeTitle)
                    .font(.headline)
                Spacer()
                Button {
                    changeWeek(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                }
                .accessibilityLabel("Next Week")
            }

            HStack(spacing: 8) {
                ForEach(weekDates, id: \.self) { date in
                    VStack(spacing: 4) {
                        Text(date.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        CalendarDayCell(
                            date: date,
                            isToday: calendar.isDateInToday(date),
                            isMarked: markedDates.contains(calendar.startOfDay(for: date)),
                            mealCount: mealCounts[calendar.startOfDay(for: date)] ?? 0
                        ) {
                            onSelect(date)
                        }
                    }
                }
            }
        }
    }

    private var weekDates: [Date] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: anchorDate) else { return [] }
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
    }

    private var weekRangeTitle: String {
        guard let first = weekDates.first, let last = weekDates.last else { return "" }
        // L10N-ES: other languages get the system's own date-range format
        // ("16–22 nov 2026"); English keeps the existing "Nov 16–22, 2026".
        if Bundle.main.preferredLocalizations.first != "en" {
            return (first..<last).formatted(.interval.month(.abbreviated).day().year())
        }
        if calendar.isDate(first, equalTo: last, toGranularity: .month) {
            return "\(first.formatted(.dateTime.month(.abbreviated).day()))–\(last.formatted(.dateTime.day())), \(last.formatted(.dateTime.year()))"
        }
        return "\(first.formatted(.dateTime.month(.abbreviated).day())) – \(last.formatted(.dateTime.month(.abbreviated).day().year()))"
    }

    private func changeWeek(by value: Int) {
        if let newDate = calendar.date(byAdding: .day, value: value * 7, to: anchorDate) {
            anchorDate = newDate
        }
    }
}

#Preview {
    @Previewable @State var anchor = Date()
    return WeekCalendarView(anchorDate: $anchor, markedDates: [Calendar.current.startOfDay(for: Date())]) { _ in }
        .padding()
}
