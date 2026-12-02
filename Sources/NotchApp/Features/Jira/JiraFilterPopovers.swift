import AppKit
import SwiftUI

struct JiraFilterPopover: View {
    @Binding var activeFilters: Set<JiraIssueQuickFilter>
    let issueScope: JiraIssueScope
    let onIssueScopeChange: (JiraIssueScope) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Фильтры задач")
                .font(.system(size: 12, weight: .semibold, design: .default))

            filterButton(
                title: "Только мои",
                systemImage: "person.crop.circle",
                isActive: issueScope == .mine
            ) {
                onIssueScopeChange(issueScope == .mine ? .allAccessible : .mine)
            }

            Divider()

            ForEach(JiraIssueQuickFilter.allCases) { filter in
                filterButton(
                    title: filter.title,
                    systemImage: filter.systemImage,
                    isActive: activeFilters.contains(filter)
                ) {
                    toggle(filter)
                }
            }

            Divider()

            Button("Сбросить") {
                activeFilters.removeAll()
                onIssueScopeChange(.allAccessible)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold, design: .default))
            .foregroundStyle(
                activeFilters.isEmpty && issueScope == .allAccessible
                    ? .secondary
                    : Color.signalCoral
            )
            .frame(minHeight: 40, alignment: .leading)
            .disabled(activeFilters.isEmpty && issueScope == .allAccessible)
        }
        .padding(14)
        .frame(width: 250)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func toggle(_ filter: JiraIssueQuickFilter) {
        if activeFilters.contains(filter) {
            activeFilters.remove(filter)
        } else {
            activeFilters.insert(filter)
        }
    }

    private func filterButton(
        title: String,
        systemImage: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: isActive ? "checkmark.square.fill" : "square")
                    .foregroundStyle(isActive ? NotchPalette.accent : .secondary)

                Text(title)
                    .foregroundStyle(.primary)

                Spacer(minLength: 8)

                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11, weight: .medium, design: .default))
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isActive ? "Включен" : "Выключен")
    }
}

struct JiraSearchPopover: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Поиск задач")
                .font(.system(size: 12, weight: .semibold, design: .default))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Ключ, название, статус…", text: $text)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                if text.isEmpty == false {
                    Button {
                        text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить поиск")
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .padding(14)
        .frame(width: 260)
        .onAppear {
            NSApp.activate(ignoringOtherApps: true)
            Task { @MainActor in isFocused = true }
        }
    }
}

struct JiraProjectListRow: View {
    let title: String
    let subtitle: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isSelected ? NotchPalette.accent : Color.clear)
                    .frame(width: 3, height: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text.opacity(0.72))
                        .lineLimit(1)

                    Text(subtitle)
                        .font(.system(size: 8, weight: .medium, design: .default))
                        .foregroundStyle(NotchPalette.text.opacity(isSelected ? 0.52 : 0.34))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .black))
                        .foregroundStyle(NotchPalette.accent)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: 104, alignment: .leading)
            .frame(minHeight: 42, alignment: .leading)
            .background(
                isSelected ? NotchPalette.accent.opacity(0.13) : NotchPalette.text.opacity(0.04),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel("Проект \(title), \(subtitle)")
    }
}
