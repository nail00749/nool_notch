import SwiftUI

struct CalendarEventsList: View {
    let events: [CalendarEvent]
    @Binding var viewMode: CalendarViewMode
    let onRefresh: () -> Void
    let onJoin: (URL) -> Void
    var onOpenSettings: (() -> Void)? = nil

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text("Ближайшие события")
                        .font(.system(size: 12, weight: .semibold, design: .default))
                        .foregroundStyle(NotchPalette.text.opacity(0.76))

                    Spacer()

                    CalendarViewModePicker(selection: $viewMode)

                    if let onOpenSettings {
                        Button(action: onOpenSettings) {
                            Image(systemName: "calendar.badge.plus")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 40, height: 40)
                        }
                        .buttonStyle(NotchButtonStyle())
                        .foregroundStyle(NotchPalette.text.opacity(0.64))
                        .accessibilityLabel("Настройки ICS-календарей")
                    }

                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(NotchButtonStyle())
                    .foregroundStyle(NotchPalette.text.opacity(0.64))
                    .accessibilityLabel("Обновить календарь")
                }

                UpcomingMeetingCard(events: events, onJoin: onJoin)

                if events.isEmpty {
                    CalendarMessagePanel(
                        icon: "calendar",
                        title: "Свободное расписание",
                        detail: "Ближайшие 14 дней без событий."
                    )
                    .frame(maxWidth: .infinity, minHeight: 90)
                } else {
                    ForEach(events) { event in
                        CalendarEventRow(event: event)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
    }
}

private struct CalendarEventRow: View {
    let event: CalendarEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: event.isAllDay ? "sun.max" : "clock")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchPalette.accent)

                if event.isAllDay {
                    Text(event.startDate, format: .dateTime.day().month(.abbreviated))
                } else {
                    Text(event.startDate, format: .dateTime.day().month(.abbreviated))
                    Text("·")
                    Text(event.startDate, style: .time)
                    Text("–")
                    Text(event.endDate, style: .time)
                }
            }
            .font(.system(size: 10, weight: .semibold, design: .default))
            .foregroundStyle(NotchPalette.text.opacity(0.58))

            Text(event.title)
                .font(.system(size: 13, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text)
                .lineLimit(2)

            Text(event.calendarTitle)
                .font(.system(size: 9, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.36))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(NotchPalette.text.opacity(0.07))
        )
        .accessibilityElement(children: .combine)
    }
}
