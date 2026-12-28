import SwiftUI

struct MacCleanerSidebar: View {
    @ObservedObject var store: MacCleanerStore
    let onSelect: (MacCleanerSection) -> Void

    @Environment(\.colorScheme) private var colorScheme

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
                .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("МОДУЛИ ОЧИСТКИ")
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(0.6)
                        .foregroundStyle(NotchPalette.muted)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)

                    ForEach(MacCleanerSection.allCases) { section in
                        CleanerSidebarRow(
                            section: section,
                            badgeText: badgeText(for: section),
                            hasSelectedItems: section != .overview && store.selectedBytes(for: section) > 0,
                            isSelected: store.selectedSection == section,
                            onSelect: { onSelect(section) }
                        )
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)

            Spacer(minLength: 0)

            Rectangle()
                .fill(NotchPalette.separator)
                .frame(height: 1)
                .padding(.horizontal, 12)

            diskSummaryFooter
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
        }
        .frame(width: 228)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(sidebarBackground)
    }

    private var brandHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "bubbles.and.sparkles")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.88))
                .frame(width: 30, height: 30)
                .background(
                    NotchPalette.accent,
                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text("Очистка Mac")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(NotchPalette.text)
                Text("NooL Cleaner")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary)
            }
        }
    }

    private var diskSummaryFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let disk = store.diskOverview {
                HStack(spacing: 6) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(diskColor(for: disk.usedFraction))
                    Text("Системный диск")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchPalette.text)
                    Spacer(minLength: 4)
                    Text("\(Int((disk.usedFraction * 100).rounded()))%")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(diskColor(for: disk.usedFraction))
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(NotchPalette.track)
                        Capsule()
                            .fill(diskColor(for: disk.usedFraction))
                            .frame(width: max(4, proxy.size.width * disk.usedFraction))
                    }
                }
                .frame(height: 5)

                Text("Свободно \(MacCleanerByteFormatter.string(disk.availableBytes)) из \(MacCleanerByteFormatter.string(disk.totalBytes))")
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.secondary)
                    .lineLimit(1)
            }

            if store.totalFreedAllTimeBytes > 0 {
                Text("Всего очищено: \(MacCleanerByteFormatter.string(store.totalFreedAllTimeBytes))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.accent)
            }
        }
    }

    private func badgeText(for section: MacCleanerSection) -> String? {
        if section == .uninstaller, store.hasScannedApps {
            let leftoverBytes = store.totalBytes(for: .uninstaller)
            if leftoverBytes > 0 { return MacCleanerByteFormatter.string(leftoverBytes) }
            return store.apps.isEmpty ? nil : "\(store.apps.count)"
        }
        guard store.lastScanDate != nil else { return nil }
        switch section {
        case .overview:
            let total = store.totalScannedBytes
            return total > 0 ? MacCleanerByteFormatter.string(total) : nil
        case .uninstaller:
            return nil
        default:
            let bytes = store.totalBytes(for: section)
            return bytes > 0 ? MacCleanerByteFormatter.string(bytes) : nil
        }
    }

    private func diskColor(for fraction: Double) -> Color {
        fraction >= 0.9 ? .signalCoral : fraction >= 0.78 ? .signalAmber : NotchPalette.accent
    }
}

private struct CleanerSidebarRow: View {
    let section: MacCleanerSection
    let badgeText: String?
    let hasSelectedItems: Bool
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

                Spacer(minLength: 4)

                if let badgeText {
                    HStack(spacing: 4) {
                        if hasSelectedItems {
                            Circle()
                                .fill(NotchPalette.accent)
                                .frame(width: 5, height: 5)
                        }
                        Text(badgeText)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(
                                hasSelectedItems || isSelected ? NotchPalette.accent : NotchPalette.muted
                            )
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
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
