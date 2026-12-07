import SwiftUI

/// A single tappable day number, with a filled circle for "today" and a
/// small dot for "has a plan" — shared by `MonthCalendarView` and
/// `WeekCalendarView` so both grids look and behave identically.
struct CalendarDayCell: View {
    let date: Date
    let isToday: Bool
    let isMarked: Bool
    /// 2.4.0 (Fix & Polish 3.6): one dot per planned dish, up to 3.
    var mealCount: Int = 0
    let onTap: () -> Void

    private var dayNumber: String {
        date.formatted(.dateTime.day())
    }

    private var dotCount: Int { isMarked ? min(max(mealCount, 1), 3) : 0 }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                Text(dayNumber)
                    .font(.subheadline)
                    .foregroundStyle(isToday ? .white : .primary)
                    .frame(width: 32, height: 32)
                    .background(isToday ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: Circle())
                HStack(spacing: 3) {
                    ForEach(0..<dotCount, id: \.self) { _ in
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 6, height: 6)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        // Seven fixed 32pt circles per row: past xLarge the day numbers
        // truncate to "1…", so the grid stops growing there.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
        .accessibilityValue(isMarked ? (mealCount > 1 ? String(localized: "\(mealCount) dishes planned") : String(localized: "Meal planned")) : "")
        .accessibilityAddTraits(isToday ? .isSelected : [])
    }
}
