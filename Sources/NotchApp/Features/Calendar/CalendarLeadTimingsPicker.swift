import SwiftUI

struct CalendarDefaultLeadTimingsSelector: View {
    let selectedTimings: [CalendarReminderLeadMinutes]
    let onToggle: (CalendarReminderLeadMinutes) -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 92), spacing: 6)
    ]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(CalendarReminderLeadMinutes.allCases) { option in
                let isSelected = selectedTimings.contains(option)
                let isOnlySelected = isSelected && selectedTimings.count == 1

                Button {
                    onToggle(option)
                } label: {
                    HStack(spacing: 4) {
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 9, weight: .bold))
                        }
                        Text(option.shortTitle)
                            .font(.system(size: 11, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)
                    .frame(maxWidth: .infinity, minHeight: 26)
                    .padding(.horizontal, 8)
                    .background(
                        isSelected ? NotchPalette.accentSurface : NotchPalette.raised,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                isSelected ? NotchPalette.accentBorder : NotchPalette.border,
                                lineWidth: 0.75
                            )
                            .allowsHitTesting(false)
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(NotchButtonStyle())
                .opacity(isOnlySelected ? 0.85 : 1)
                .help(option.title)
            }
        }
    }
}

struct CalendarLeadTimingsPicker: View {
    let selection: CalendarNotificationPreference
    let defaultTimings: [CalendarReminderLeadMinutes]
    let onSelectPreference: (CalendarNotificationPreference) -> Void
    let onToggleCustomTiming: (CalendarReminderLeadMinutes) -> Void

    @State private var isPresented = false

    private var customTimings: Set<CalendarReminderLeadMinutes> {
        if case .custom(let timings) = selection {
            return Set(timings)
        }
        return []
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 6) {
                Text(selection.summary(defaultTimings: defaultTimings))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(selection == .disabled ? NotchPalette.secondary : NotchPalette.text)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 2)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(NotchPalette.secondary)
            }
            .padding(.horizontal, 9)
            .frame(width: 172, height: 24)
            .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle())
        .help(selection.fullSummary(defaultTimings: defaultTimings))
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            popoverContent
        }
    }

    private var popoverContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            modeRow(
                title: "По умолчанию",
                subtitle: CalendarReminderLeadMinutes.summary(for: defaultTimings),
                isSelected: selection == .useDefault
            ) {
                onSelectPreference(.useDefault)
                isPresented = false
            }

            modeRow(
                title: "Выкл",
                subtitle: nil,
                isSelected: selection == .disabled
            ) {
                onSelectPreference(.disabled)
                isPresented = false
            }

            Divider()
                .padding(.vertical, 2)

            Text("Свои напоминания (можно несколько)")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(NotchPalette.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 2) {
                ForEach(CalendarReminderLeadMinutes.allCases) { option in
                    let isChecked = customTimings.contains(option)
                    Button {
                        onToggleCustomTiming(option)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(isChecked ? NotchPalette.accent : NotchPalette.secondary)
                            Text(option.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(NotchPalette.text)
                            Spacer(minLength: 4)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(
                            isChecked ? NotchPalette.accentSurface : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(width: 230)
    }

    private func modeRow(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NotchPalette.text)
                    if let subtitle {
                        Text(subtitle)
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(NotchPalette.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(
                isSelected ? NotchPalette.accentSurface : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
