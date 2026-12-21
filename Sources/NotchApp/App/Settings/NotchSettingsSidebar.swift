import AppKit
import SwiftUI

struct NotchSettingsSidebar: View {
    let visibleSections: [NotchSettingsSection]
    let selectedSection: NotchSettingsSection
    let onSelect: (NotchSettingsSection) -> Void

    @State private var searchQuery = ""
    @State private var isQuitHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var filteredSections: [NotchSettingsSection] {
        visibleSections.filter { $0.matches(query: searchQuery) }
    }

    private var groupedSections: [(group: NotchSettingsGroup, sections: [NotchSettingsSection])] {
        NotchSettingsGroup.allCases.compactMap { group in
            let matching = filteredSections.filter { $0.group == group }
            return matching.isEmpty ? nil : (group, matching)
        }
    }

    private var sidebarBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.055, green: 0.062, blue: 0.078)
            : Color(nsColor: .underPageBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brandHeader
                .padding(.top, 36)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)

            searchField
                .padding(.horizontal, 12)
                .padding(.bottom, 12)

            ScrollView {
                if groupedSections.isEmpty {
                    Text("Ничего не найдено")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NotchPalette.muted)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 28)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(groupedSections, id: \.group.id) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.group.title.uppercased())
                                    .font(.system(size: 10, weight: .semibold))
                                    .tracking(0.6)
                                    .foregroundStyle(NotchPalette.muted)
                                    .padding(.horizontal, 10)
                                    .padding(.bottom, 4)

                                ForEach(entry.sections) { section in
                                    SidebarSectionRow(
                                        section: section,
                                        isSelected: selectedSection == section,
                                        onSelect: { onSelect(section) }
                                    )
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 12)
                }
            }
            .scrollIndicators(.automatic)

            Rectangle()
                .fill(NotchPalette.separator)
                .frame(height: 1)
                .padding(.horizontal, 12)

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "power")
                        .font(.system(size: 11.5, weight: .semibold))
                    Text("Выйти из NooL App")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(isQuitHovered ? Color.signalCoral : NotchPalette.secondary)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .padding(.horizontal, 10)
                .background(
                    isQuitHovered ? Color.signalCoral.opacity(0.10) : .clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
            }
            .buttonStyle(NotchButtonStyle())
            .onHover { isQuitHovered = $0 }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
        }
        .frame(width: 224)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(sidebarBackground)
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "rectangle.topthird.inset.filled")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.88))
                .frame(width: 30, height: 30)
                .background(
                    NotchPalette.accent,
                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text("NooL App")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(NotchPalette.text)
                Text("Настройки")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.muted)

            TextField("Поиск…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(NotchPalette.text)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.muted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Очистить поиск")
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 28)
        .background(
            NotchPalette.raised,
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }
}

private struct SidebarSectionRow: View {
    let section: NotchSettingsSection
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 9) {
                Image(systemName: section.iconName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(
                        isSelected
                            ? NotchPalette.accent
                            : (isHovered ? NotchPalette.text : NotchPalette.secondary)
                    )
                    .frame(width: 22, height: 22)
                    .background(
                        isSelected
                            ? NotchPalette.accentSurface
                            : NotchPalette.raised.opacity(isHovered ? 1 : 0.6),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )

                Text(section.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? NotchPalette.text
                            : (isHovered ? NotchPalette.text.opacity(0.9) : NotchPalette.secondary)
                    )
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(
                isSelected
                    ? NotchPalette.raisedHover
                    : (isHovered ? NotchPalette.raised : .clear),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
