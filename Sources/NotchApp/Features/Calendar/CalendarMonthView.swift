import SwiftUI

struct CalendarMonthView: View {
    @ObservedObject var model: NotchViewModel
    @Binding var displayedMonth: Date
    @Binding var selectedDate: Date?
    @Binding var viewMode: CalendarViewMode
    let upcomingEvents: [CalendarEvent]

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    private var monthKey: CalendarMonthKey {
        CalendarMonthKey(date: displayedMonth)
    }

    private var monthEvents: [CalendarEvent] {
        model.calendarEvents(for: displayedMonth)
    }

    private var monthTitle: String {
        displayedMonth.formatted(
            Date.FormatStyle()
                .locale(Locale(identifier: "ru_RU"))
                .month(.wide)
                .year()
        )
    }

    private var weekdayTitles: [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let firstWeekdayIndex = calendar.firstWeekday - 1
        return (0..<7).map { offset in
            symbols[(firstWeekdayIndex + offset) % symbols.count]
        }
    }

    private var monthCells: [Date?] {
        let startDate = monthKey.startDate
        guard let dayRange = calendar.range(of: .day, in: .month, for: startDate) else {
            return []
        }

        let leadingEmptyDays = (calendar.component(.weekday, from: startDate) - calendar.firstWeekday + 7) % 7
        var cells = Array(repeating: Optional<Date>.none, count: leadingEmptyDays)
        cells += dayRange.compactMap { day in
            calendar.date(byAdding: .day, value: day - 1, to: startDate)
        }

        while cells.count % 7 != 0 {
            cells.append(nil)
        }
        return cells
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                CalendarViewModePicker(selection: $viewMode)

                Spacer(minLength: 4)

                Button {
                    shiftMonth(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.text.opacity(0.7))
                .accessibilityLabel("Предыдущий месяц")

                Text(monthTitle)
                    .font(.system(size: 13, weight: .semibold, design: .default))
                    .foregroundStyle(NotchPalette.text)
                    .lineLimit(1)
                    .frame(minWidth: 108, alignment: .center)

                Button {
                    shiftMonth(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.text.opacity(0.7))
                .accessibilityLabel("Следующий месяц")
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 3) {
                    HStack(spacing: 2) {
                        ForEach(weekdayTitles, id: \.self) { weekday in
                            Text(weekday)
                                .font(.system(size: 9, weight: .semibold, design: .default))
                                .foregroundStyle(NotchPalette.text.opacity(0.36))
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 16)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7),
                        spacing: 2
                    ) {
                        ForEach(Array(monthCells.enumerated()), id: \.offset) { item in
                            if let date = item.element {
                                CalendarDayCell(
                                    date: date,
                                    isSelected: selectedDate.map { calendar.isDate($0, inSameDayAs: date) } ?? false,
                                    isToday: calendar.isDateInToday(date),
                                    hasEvents: events(on: date).isEmpty == false,
                                    onSelect: { selectedDate = date }
                                )
                            } else {
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                            }
                        }
                    }
                }
                .frame(width: 300)

                TimelineView(.periodic(from: .now, by: 60)) { context in
                    let dayEvents = selectedDate.map(events(on:)) ?? []
                    CalendarDayDetails(
                        date: selectedDate,
                        events: dayEvents,
                        isLoading: model.loadingCalendarMonth == monthKey,
                        nextEvent: CalendarSidebarEvents.next(
                            in: upcomingEvents + monthEvents,
                            excluding: dayEvents, at: context.date)
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 14)
    }

    private func shiftMonth(by value: Int) {
        guard let nextMonth = calendar.date(byAdding: .month, value: value, to: displayedMonth) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.18)) {
            displayedMonth = nextMonth
        }
    }

    private func events(on date: Date) -> [CalendarEvent] {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return []
        }

        return monthEvents.filter { event in
            event.startDate < dayEnd && event.endDate > dayStart
        }
    }
}

private struct CalendarDayCell: View {
    let date: Date
    let isSelected: Bool
    let isToday: Bool
    let hasEvents: Bool
    let onSelect: () -> Void

    private var calendar: Calendar { Calendar(identifier: .gregorian) }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 11, weight: isToday ? .bold : .medium, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(
                        isToday ? NotchPalette.accent : (isSelected ? NotchPalette.text : NotchPalette.text.opacity(0.72))
                    )

                Circle()
                    .fill(hasEvents ? NotchPalette.accent : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 40)
            .background(
                isSelected ? NotchPalette.text.opacity(0.15) : .clear,
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
        }
        .buttonStyle(NotchButtonStyle())
        .accessibilityLabel(date.formatted(.dateTime.day().month(.wide)))
        .accessibilityHint(hasEvents ? "Есть события" : "Нет событий")
    }
}
