import SwiftUI

struct ExpandedNotchHeader: View {
    let title: String
    let physicalNotchSize: CGSize
    let sideWingWidth: CGFloat?
    let showsMascot: Bool
    let isPinned: Bool
    let onTogglePin: () -> Void
    let onShowSettings: () -> Void

    private var sideHeaderHeight: CGFloat {
        max(40, physicalNotchSize.height)
    }

    var body: some View {
        if let sideWingWidth {
            HStack(alignment: .top, spacing: 0) {
                leadingContent
                    .padding(.leading, 22)
                    .frame(
                        width: sideWingWidth,
                        height: sideHeaderHeight,
                        alignment: .leading
                    )

                PhysicalNotchSafeZone(size: physicalNotchSize)
                    .frame(
                        width: physicalNotchSize.width,
                        height: physicalNotchSize.height,
                        alignment: .top
                    )

                trailingContent
                    .padding(.trailing, 18)
                    .frame(
                        width: sideWingWidth,
                        height: sideHeaderHeight,
                        alignment: .trailing
                    )
            }
            .frame(height: sideHeaderHeight, alignment: .top)
            .padding(.bottom, 6)
        } else {
            HStack(spacing: 10) {
                leadingContent
                Spacer()
                trailingContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, NotchLayout.expandedTopPadding)
            .padding(.bottom, 6)
        }
    }

    private var leadingContent: some View {
        Text(title)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(NotchPalette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
    }

    private var trailingContent: some View {
        HStack(spacing: 8) {
            if showsMascot, sideWingWidth.map({ $0 >= 146 }) ?? true {
                NoolWavingMascot()
                    .frame(width: 32, height: 40)
            }

            HeaderButton(
                icon: isPinned ? "pin.fill" : "pin",
                label: isPinned ? "Снять закрепление чёлки" : "Оставить чёлку открытой",
                isSelected: isPinned,
                action: onTogglePin
            )

            HeaderButton(
                icon: "gearshape",
                label: "Открыть настройки",
                action: onShowSettings
            )
        }
    }
}

private struct HeaderButton: View {
    let icon: String
    let label: String
    var isSelected = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text.opacity(0.85))
                .frame(width: 40, height: 40)
                .background(
                    isSelected ? NotchPalette.accent.opacity(0.18) : NotchPalette.raised,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
        }
        .buttonStyle(NotchButtonStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(label)
    }
}
