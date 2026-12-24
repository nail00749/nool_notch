import SwiftUI

struct HomeAssistantEntityCard: View {
    let entity: HomeAssistantEntity
    let areaName: String?
    let isFavorite: Bool
    let isInFlight: Bool
    let compact: Bool
    let onToggle: () -> Void
    let onSetBrightness: (Int) -> Void
    let onOpenCover: () -> Void
    let onStopCover: () -> Void
    let onCloseCover: () -> Void
    let onSetCoverPosition: (Int) -> Void
    let onSetFanPercentage: (Int) -> Void
    let onToggleFavorite: () -> Void

    @State private var sliderValue: Double = 0
    @State private var isDraggingSlider = false
    @State private var isHovered = false

    private var accentColor: Color {
        if entity.isUnavailable { return NotchPalette.muted }
        switch entity.domain {
        case .light, .waterHeater:
            return entity.isActive ? Color.signalAmber : NotchPalette.secondary
        case .humidifier, .climate, .tv:
            return entity.isActive ? NotchPalette.accent : NotchPalette.secondary
        case .switch, .inputBoolean, .fan, .lock:
            return entity.isActive ? Color.signalMint : NotchPalette.secondary
        case .cover:
            return entity.isActive ? NotchPalette.accent : NotchPalette.secondary
        case .binarySensor:
            if entity.isActive {
                let alertClasses: Set<String> = ["moisture", "smoke", "gas", "co"]
                return alertClasses.contains(entity.deviceClass ?? "")
                    ? Color.signalCoral
                    : Color.signalAmber
            }
            return NotchPalette.secondary
        case .sensor:
            return NotchPalette.accent
        }
    }

    private var hasInlineSlider: Bool {
        guard !entity.isUnavailable else { return false }
        switch entity.domain {
        case .light: return entity.isActive && entity.supportsBrightness
        case .fan: return entity.isActive && entity.supportsPercentage
        case .cover: return entity.supportsPosition
        default: return false
        }
    }

    private var currentSliderPercent: Double {
        switch entity.domain {
        case .light: Double(entity.brightnessPercent)
        case .fan: Double(entity.percentage ?? (entity.isActive ? 100 : 0))
        case .cover: Double(entity.currentPosition ?? (entity.isActive ? 100 : 0))
        default: 0
        }
    }

    private var subtitleAreaText: String? {
        guard let areaName, !areaName.isEmpty else { return nil }
        if entity.friendlyName.localizedCaseInsensitiveContains(areaName) {
            return nil
        }
        return areaName
    }

    private var canTapTileToToggle: Bool {
        entity.domain.isControllable && entity.domain != .cover && !entity.isUnavailable && !isInFlight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                iconBadge

                VStack(alignment: .leading, spacing: 2) {
                    Text(entity.friendlyName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(entity.isUnavailable ? NotchPalette.muted : NotchPalette.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 4) {
                        Text(entity.formattedState)
                            .foregroundStyle(entity.isActive || entity.domain == .sensor ? accentColor : NotchPalette.secondary)
                            .fontWeight(entity.domain == .sensor ? .semibold : .medium)
                            .monospacedDigit()

                        if let area = subtitleAreaText {
                            Text("·")
                                .foregroundStyle(NotchPalette.muted)
                            Text(area)
                                .foregroundStyle(NotchPalette.muted)
                        }
                    }
                    .font(.system(size: 10))
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                favoriteButton
            }

            if entity.domain == .cover && !entity.isUnavailable {
                coverControlsRow
            } else if hasInlineSlider {
                sliderRow
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tileBackground, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tileBorderColor, lineWidth: entity.isActive ? 1 : 0.75)
        }
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .onTapGesture {
            if canTapTileToToggle {
                onToggle()
            }
        }
        .onHover { hovering in
            isHovered = hovering
        }
        .opacity(entity.isUnavailable ? 0.55 : 1)
        .animation(.easeOut(duration: 0.14), value: entity.isActive)
        .onAppear {
            sliderValue = currentSliderPercent
        }
        .onChange(of: currentSliderPercent) { _, newValue in
            if !isDraggingSlider {
                sliderValue = newValue
            }
        }
        .contextMenu {
            if canTapTileToToggle {
                Button(entity.isActive ? "Выключить" : "Включить") { onToggle() }
            }
            Button(isFavorite ? "Убрать из избранного" : "Добавить в избранное") {
                onToggleFavorite()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(entity.friendlyName), \(entity.formattedState)")
    }

    private var tileBackground: Color {
        if entity.isActive {
            return accentColor.opacity(isHovered ? 0.22 : 0.14)
        }
        return isHovered ? NotchPalette.raisedHover : NotchPalette.raised
    }

    private var tileBorderColor: Color {
        if entity.isActive {
            return accentColor.opacity(0.45)
        }
        return isHovered ? Color.white.opacity(0.18) : NotchPalette.border
    }

    private var iconBadge: some View {
        ZStack {
            Circle()
                .fill(entity.isActive ? accentColor : Color.white.opacity(0.09))
                .frame(width: 26, height: 26)

            if isInFlight {
                ProgressView()
                    .controlSize(.mini)
            } else {
                Image(systemName: entity.symbolName)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(entity.isActive ? Color.black.opacity(0.85) : accentColor)
            }
        }
        .padding(.top, 1)
    }

    private var favoriteButton: some View {
        Button(action: onToggleFavorite) {
            Image(systemName: isFavorite ? "star.fill" : "star")
                .font(.system(size: 10))
                .foregroundStyle(isFavorite ? Color.signalAmber : NotchPalette.secondary)
                .frame(width: 20, height: 20)
                .opacity(isFavorite ? 1 : (isHovered ? 0.85 : 0.45))
        }
        .buttonStyle(.plain)
        .help(isFavorite ? "Убрать из избранного" : "В избранное")
        .accessibilityLabel(isFavorite ? "Убрать \(entity.friendlyName) из избранного" : "Добавить \(entity.friendlyName) в избранное")
    }

    private var coverControlsRow: some View {
        HStack(spacing: 4) {
            coverActionButton(symbol: "chevron.up", help: "Открыть", action: onOpenCover)
            coverActionButton(symbol: "stop.fill", help: "Стоп", action: onStopCover)
            coverActionButton(symbol: "chevron.down", help: "Закрыть", action: onCloseCover)
            if entity.supportsPosition {
                sliderRow
            }
        }
    }

    private func coverActionButton(
        symbol: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(NotchPalette.text)
                .frame(width: 22, height: 20)
                .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("\(help) \(entity.friendlyName)")
    }

    private var sliderRow: some View {
        HStack(spacing: 5) {
            Slider(
                value: $sliderValue,
                in: 0...100,
                step: 5
            ) { editing in
                isDraggingSlider = editing
                if !editing {
                    commitSliderValue(Int(sliderValue.rounded()))
                }
            }
            .controlSize(.mini)
            .tint(accentColor)

            Text("\(Int(sliderValue.rounded()))%")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)
                .monospacedDigit()
                .frame(width: 28, alignment: .trailing)
        }
    }

    private func commitSliderValue(_ percent: Int) {
        switch entity.domain {
        case .light: onSetBrightness(percent)
        case .fan: onSetFanPercentage(percent)
        case .cover: onSetCoverPosition(percent)
        default: break
        }
    }
}
