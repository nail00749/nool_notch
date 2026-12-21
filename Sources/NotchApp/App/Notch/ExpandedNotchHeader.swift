import SwiftUI

struct ExpandedNotchHeader: View {
    let title: String
    let physicalNotchSize: CGSize
    let sideWingWidth: CGFloat?
    let showsMascot: Bool
    let isPinned: Bool
    let onToggleMirror: () -> Void
    let onToggleCleaningMode: () -> Void
    let onTogglePin: () -> Void
    let onShowSettings: () -> Void

    private var sideHeaderHeight: CGFloat {
        max(34, physicalNotchSize.height)
    }

    var body: some View {
        if let sideWingWidth {
            HStack(alignment: .center, spacing: 0) {
                leadingContent
                    .padding(.leading, 20)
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
                    .padding(.trailing, 16)
                    .frame(
                        width: sideWingWidth,
                        height: sideHeaderHeight,
                        alignment: .trailing
                    )
            }
            .frame(height: sideHeaderHeight, alignment: .top)
            .padding(.bottom, 4)
        } else {
            HStack(spacing: 10) {
                leadingContent
                Spacer()
                trailingContent
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 6)
        }
    }

    private var leadingContent: some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .tracking(-0.2)
            .foregroundStyle(NotchPalette.text)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    private var trailingContent: some View {
        HStack(spacing: 6) {
            if showsMascot, sideWingWidth.map({ $0 >= 170 }) ?? true {
                NoolWavingMascot()
                    .frame(width: 26, height: 32)
            }

            HeaderButton(
                icon: "web.camera",
                label: "Зеркало (вебкамера)",
                action: onToggleMirror
            )

            HeaderButton(
                icon: "lock.fill",
                label: "Режим чистки (блокировка экрана и клавиатуры)",
                action: onToggleCleaningMode
            )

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

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(
                    isSelected
                        ? NotchPalette.accent
                        : (isHovered ? NotchPalette.text : NotchPalette.secondary)
                )
                .frame(width: 28, height: 28)
                .background(
                    isSelected
                        ? NotchPalette.accentSurface
                        : (isHovered ? NotchPalette.raisedHover : NotchPalette.raised),
                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(
                            isSelected ? NotchPalette.accentBorder : NotchPalette.border,
                            lineWidth: 0.75
                        )
                        .allowsHitTesting(false)
                }
        }
        .buttonStyle(NotchButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(label)
    }
}
