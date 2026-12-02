import SwiftUI

struct CalendarDayDetails: View {
    let date: Date?
    let events: [CalendarEvent]
    let isLoading: Bool
    let nextEvent: CalendarEvent?

    private var dateTitle: String {
        guard let date else { return "Выберите день" }
        return date.formatted(
            Date.FormatStyle()
                .locale(Locale(identifier: "ru_RU"))
                .weekday(.wide)
                .day()
                .month(.wide)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(dateTitle)
                .font(.system(size: 12, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text)
                .lineLimit(2)

            if isLoading {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(NotchPalette.accent)
                    Text("Загружаю…")
                }
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.42))
            } else if events.isEmpty {
                Text("Нет событий")
                    .font(.system(size: 10, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.text.opacity(0.36))
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(events) { event in
                            CalendarDayEventRow(event: event)
                        }
                    }
                }
            }

            if let nextEvent {
                Rectangle().fill(NotchPalette.text.opacity(0.10)).frame(height: 1)
                    .padding(.vertical, 5)
                Text("Ближайшее событие")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.52))
                Text(nextEvent.startDate.formatted(
                    Date.FormatStyle().locale(Locale(identifier: "ru_RU"))
                        .day().month(.wide).weekday(.wide)))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.accent)
                CalendarDayEventRow(event: nextEvent)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(NotchPalette.text.opacity(0.06))
        )
    }
}

enum CalendarSidebarEvents {
    static func next(in events: [CalendarEvent], excluding visible: [CalendarEvent],
                     at now: Date) -> CalendarEvent? {
        let visibleIDs = Set(visible.map(\.id))
        return events.filter { $0.startDate >= now && !visibleIDs.contains($0.id) }
            .min {
                $0.startDate == $1.startDate ? $0.id < $1.id : $0.startDate < $1.startDate
            }
    }
}

private struct CalendarDayEventRow: View {
    let event: CalendarEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: event.isAllDay ? "sun.max" : "clock")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(NotchPalette.accent)

                if event.isAllDay {
                    Text("Весь день")
                } else {
                    Text(event.startDate, style: .time)
                    Text("–")
                    Text(event.endDate, style: .time)
                }
            }
            .font(.system(size: 9, weight: .semibold, design: .default))
            .foregroundStyle(NotchPalette.text.opacity(0.52))

            Text(event.title)
                .font(.system(size: 10, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.88))
                .lineLimit(2)

            Text(event.calendarTitle)
                .font(.system(size: 8, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.32))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
