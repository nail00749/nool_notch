import SwiftUI

struct CalendarPanel: View {
    @ObservedObject var model: NotchViewModel
    var onOpenSettings: (() -> Void)? = nil

    var body: some View {
        Group {
            switch model.calendarState {
            case .idle:
                CalendarMessagePanel(
                    icon: "calendar",
                    title: "Календарь",
                    detail: "Готовлю ближайшие события…"
                )
            case .loading:
                CalendarMessagePanel(
                    icon: "calendar",
                    title: "Загружаю события…",
                    detail: "Запрашиваю события из календарей.",
                    showsProgress: true
                )
            case .denied:
                if let onOpenSettings {
                    CalendarMessagePanel(
                        icon: "calendar.badge.exclamationmark",
                        title: "Нет доступа к календарю",
                        detail: "Разрешите доступ к macOS Calendar или подключите ICS-календарь (например, Яндекс) в настройках.",
                        actionTitle: "Настроить ICS",
                        action: onOpenSettings,
                        secondaryActionTitle: "Повторить",
                        secondaryAction: { model.refreshCalendar() }
                    )
                } else {
                    CalendarMessagePanel(
                        icon: "calendar.badge.exclamationmark",
                        title: "Нет доступа к календарю",
                        detail: "Разрешите доступ к macOS Calendar или подключите ICS-календарь (например, Яндекс) в настройках.",
                        actionTitle: "Повторить",
                        action: { model.refreshCalendar() }
                    )
                }
            case .loaded(let snapshot):
                CalendarPanelContent(
                    model: model,
                    snapshot: snapshot,
                    onOpenSettings: onOpenSettings
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            if model.selectedPanel == .calendar {
                model.loadCalendarIfNeeded()
            }
        }
        .onChange(of: model.selectedPanel) { _, panel in
            if panel == .calendar {
                model.loadCalendarIfNeeded()
            }
        }
    }
}

private struct CalendarPanelContent: View {
    @ObservedObject var model: NotchViewModel
    let snapshot: CalendarSnapshot
    let onOpenSettings: (() -> Void)?

    @State private var displayedMonth = CalendarMonthKey(date: Date()).startDate
    @State private var selectedDate: Date?

    var body: some View {
        Group {
            switch model.calendarViewMode {
            case .list:
                CalendarEventsList(
                    events: snapshot.upcomingEvents,
                    viewMode: $model.calendarViewMode,
                    onRefresh: model.refreshCalendar,
                    onJoin: model.openMeetingURL,
                    onOpenSettings: onOpenSettings
                )
            case .month:
                ScrollView(.vertical) {
                    CalendarMonthView(
                        model: model,
                        displayedMonth: $displayedMonth,
                        selectedDate: $selectedDate,
                        viewMode: $model.calendarViewMode,
                        upcomingEvents: snapshot.sidebarUpcomingEvents
                    )
                    .frame(minHeight: 320)
                }
                .scrollIndicators(.visible)
            }
        }
        .onAppear {
            selectInitialDate()
            model.loadCalendarMonthIfNeeded(for: displayedMonth)
        }
        .onChange(of: displayedMonth) { _, month in
            selectedDate = CalendarMonthKey(date: month).startDate
            model.loadCalendarMonthIfNeeded(for: month)
        }
        .onChange(of: snapshot) { _, _ in
            model.loadCalendarMonthIfNeeded(for: displayedMonth)
        }
    }

    private func selectInitialDate() {
        guard selectedDate == nil else { return }

        let month = CalendarMonthKey(date: displayedMonth)
        selectedDate = CalendarMonthKey(date: Date()).year == month.year
            && CalendarMonthKey(date: Date()).month == month.month
            ? Date()
            : month.startDate
    }
}

struct CalendarViewModePicker: View {
    @Binding var selection: CalendarViewMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(CalendarViewMode.allCases) { mode in
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = mode
                    }
                } label: {
                    Image(systemName: mode.iconName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selection == mode ? NotchPalette.text : NotchPalette.text.opacity(0.46))
                        .frame(width: 40, height: 40)
                        .background(
                            selection == mode ? NotchPalette.text.opacity(0.14) : .clear,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                }
                .buttonStyle(NotchButtonStyle())
                .accessibilityLabel(mode.accessibilityLabel)
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
            }
        }
        .padding(2)
        .background(NotchPalette.text.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct CalendarMessagePanel: View {
    let icon: String
    let title: String
    let detail: String
    var showsProgress = false
    var actionTitle: String?
    var action: (() -> Void)?
    var secondaryActionTitle: String?
    var secondaryAction: (() -> Void)?

    var body: some View {
        VStack(spacing: 11) {
            if showsProgress {
                ProgressView()
                    .controlSize(.small)
                    .tint(NotchPalette.accent)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 25, weight: .light))
                    .foregroundStyle(NotchPalette.accent)
            }

            Text(title)
                .font(.system(size: 16, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text)

            Text(detail)
                .font(.system(size: 11, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.42))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 270)

            if actionTitle != nil || secondaryActionTitle != nil {
                HStack(spacing: 12) {
                    if let actionTitle, let action {
                        Button(actionTitle, action: action)
                            .font(.system(size: 11, weight: .semibold, design: .default))
                            .foregroundStyle(NotchPalette.accent)
                            .frame(minWidth: 40, minHeight: 40)
                            .buttonStyle(NotchButtonStyle())
                    }

                    if let secondaryActionTitle, let secondaryAction {
                        Button(secondaryActionTitle, action: secondaryAction)
                            .font(.system(size: 11, weight: .semibold, design: .default))
                            .foregroundStyle(NotchPalette.text.opacity(0.68))
                            .frame(minWidth: 40, minHeight: 40)
                            .buttonStyle(NotchButtonStyle())
                    }
                }
            }
        }
        .padding(20)
    }
}
