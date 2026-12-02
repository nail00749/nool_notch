import NotchCore
import SwiftUI

struct NotchLimitsDisplayCard: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        SettingsCard(
            title: "Панель лимитов",
            icon: "rectangle.topthird.inset.filled"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Режим")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.46))

                HStack(spacing: 8) {
                    ForEach(CompactQuotaDisplayMode.allCases) { mode in
                        quotaDisplayModeButton(mode)
                    }
                }

                if model.compactQuotaDisplayMode == .top {
                    topModeContent
                } else if model.compactQuotaDisplayMode == .wave {
                    waveModeContent
                } else {
                    stackModeContent
                }
            }
        }
    }

    @ViewBuilder
    private var topModeContent: some View {
        HStack(spacing: 10) {
            Text("Источник справа")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.text.opacity(0.58))

            Spacer()

            Picker("", selection: compactQuotaProviderBinding) {
                ForEach(model.visibleQuotaProviders, id: \.id) { provider in
                    Text(provider.displayName).tag(provider.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }

        HStack(spacing: 9) {
            QuotaProviderBrandIcon(
                providerID: model.compactQuotaProviderID,
                size: 14,
                color: NotchPalette.text.opacity(0.88)
            )
            .frame(width: 24, height: 24)
            .background(
                NotchPalette.accent.opacity(0.12),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(model.compactQuotaProviderName)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.82))
                Text("Недельный лимит")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(NotchPalette.text.opacity(0.38))
            }

            Spacer()

            Text(compactQuotaPreviewText)
                .font(.system(size: 15, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(compactQuotaPreviewColor)
        }
        .padding(10)
        .background(
            Color.black.opacity(0.34),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
    }

    @ViewBuilder
    private var waveModeContent: some View {
        HStack(spacing: 10) {
            Text("Сторона")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.text.opacity(0.58))

            Spacer()

            Picker("", selection: quotaPanelEdgeBinding) {
                ForEach(QuotaPanelEdge.allCases) { edge in
                    Text(edge.title).tag(edge)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }

        HStack(spacing: 9) {
            Image(systemName: model.quotaPanelEdge == .left
                ? "sidebar.left"
                : "sidebar.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 24, height: 24)
                .background(
                    NotchPalette.accent.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(model.quotaPanelEdge == .left
                    ? "Панель у левого края"
                    : "Панель у правого края")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.82))
                Text("Черная метка у края раскрывает панель. Детали появляются при наведении на кольцо")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(NotchPalette.text.opacity(0.38))
            }
            Spacer()
        }
        .padding(10)
        .background(
            Color.black.opacity(0.34),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
    }

    @ViewBuilder
    private var stackModeContent: some View {
        Text("Угол появления")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(NotchPalette.text.opacity(0.46))

        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ],
            spacing: 8
        ) {
            ForEach(QuotaStackCorner.allCases) { corner in
                quotaStackCornerButton(corner)
            }
        }

        HStack(spacing: 9) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 24, height: 24)
                .background(
                    NotchPalette.accent.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(model.quotaStackCorner.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.82))
                Text("Наведите на метку в углу — лимиты раскроются каскадом")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(NotchPalette.text.opacity(0.38))
            }
            Spacer()
        }
        .padding(10)
        .background(
            Color.black.opacity(0.34),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
    }

    private var compactQuotaProviderBinding: Binding<String> {
        Binding(
            get: { model.compactQuotaProviderID },
            set: model.setCompactQuotaProvider
        )
    }

    private var quotaPanelEdgeBinding: Binding<QuotaPanelEdge> {
        Binding(
            get: { model.quotaPanelEdge },
            set: model.setQuotaPanelEdge
        )
    }

    private func quotaDisplayModeButton(_ mode: CompactQuotaDisplayMode) -> some View {
        let isSelected = model.compactQuotaDisplayMode == mode
        return Button {
            model.setCompactQuotaDisplayMode(mode)
        } label: {
            VStack(spacing: 6) {
                Image(systemName: quotaDisplayModeIcon(mode))
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text.opacity(0.58))
                    .frame(height: 20)
                Text(mode.title)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isSelected ? NotchPalette.text.opacity(0.92) : NotchPalette.text.opacity(0.54))
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                isSelected ? NotchPalette.accent.opacity(0.12) : Color.black.opacity(0.26),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? NotchPalette.accent.opacity(0.42) : NotchPalette.text.opacity(0.06),
                        lineWidth: 0.75
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Режим лимитов: \(mode.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func quotaStackCornerButton(_ corner: QuotaStackCorner) -> some View {
        let isSelected = model.quotaStackCorner == corner
        return Button {
            model.setQuotaStackCorner(corner)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: quotaStackCornerIcon(corner))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.text.opacity(0.48))
                Text(corner.title)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(isSelected ? NotchPalette.text.opacity(0.88) : NotchPalette.text.opacity(0.48))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                isSelected ? NotchPalette.accent.opacity(0.10) : Color.black.opacity(0.24),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(
                        isSelected ? NotchPalette.accent.opacity(0.36) : NotchPalette.text.opacity(0.05),
                        lineWidth: 0.75
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(corner.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func quotaDisplayModeIcon(_ mode: CompactQuotaDisplayMode) -> String {
        switch mode {
        case .top: "rectangle.topthird.inset.filled"
        case .wave: "sidebar.right"
        case .stack: "square.stack.3d.up.fill"
        }
    }

    private func quotaStackCornerIcon(_ corner: QuotaStackCorner) -> String {
        switch corner {
        case .topLeft: "arrow.down.right"
        case .topRight: "arrow.down.left"
        case .bottomLeft: "arrow.up.right"
        case .bottomRight: "arrow.up.left"
        }
    }

    private var compactQuotaPreviewText: String {
        model.compactWeeklyRemainingRatio.map {
            "\(Int((min(max($0, 0), 1) * 100).rounded()))%"
        } ?? "--"
    }

    private var compactQuotaPreviewColor: Color {
        guard let ratio = model.compactWeeklyRemainingRatio else {
            return NotchPalette.text.opacity(0.34)
        }
        return ratio < 0.2 ? Color.signalCoral : Color.signalMint
    }
}
