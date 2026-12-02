import SwiftUI

struct NotchCustomizationLayoutPage: View {
    @ObservedObject var settings: NotchCustomizationSettings

    var body: some View {
        VStack(spacing: 12) {
            SettingsCard(title: "Кнопки вокруг чёлки", icon: "rectangle.inset.filled") {
                VStack(spacing: 14) {
                    NotchCustomizationLayoutPreview(settings: settings)
                    VStack(alignment: .leading, spacing: 16) {
                        quickActionColumn(.leading)
                        quickActionColumn(.trailing)
                        quickActionColumn(.bottom)
                    }
                    Text("Добавляйте действия, меняйте их расположение и порядок. Для каждого действия можно задать своё название.")
                        .settingsHintStyle()
                }
            }

            SettingsCard(title: "Размер", icon: "arrow.up.left.and.arrow.down.right") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ForEach(NotchLayoutPreset.allCases) { preset in
                            Button { settings.apply(preset) } label: {
                                VStack(spacing: 10) {
                                    Image(systemName: preset == .compact ? "rectangle.compress.vertical" : "arrow.up.left.and.arrow.down.right")
                                        .font(.system(size: 23, weight: .medium))
                                    Text(preset.title)
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 88)
                                .foregroundStyle(settings.layoutPreset == preset ? Color.accentColor : Color.primary)
                                .background(settings.layoutPreset == preset ? Color.accentColor.opacity(0.10) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 14))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14)
                                        .strokeBorder(settings.layoutPreset == preset ? Color.accentColor : .clear, lineWidth: 1.5)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(settings.layoutPreset == preset ? .isSelected : [])
                        }
                    }

                    dimensionSlider(
                        title: "Ширина",
                        value: expandedWidthBinding,
                        range: NotchCustomizationSettings.expandedWidthRange,
                        unit: "px"
                    )
                    dimensionSlider(
                        title: "Максимальная высота",
                        value: maxExpandedHeightBinding,
                        range: NotchCustomizationSettings.maxExpandedHeightRange,
                        unit: "px"
                    )

                    Toggle("Показывать контур чёлки", isOn: $settings.showsOutline)
                }
            }
        }
    }

    private func quickActionColumn(_ placement: NotchQuickActionPlacement) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(placement.title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NotchPalette.secondary)
                Spacer()
                if settings.actions(at: placement).count < placement.capacity {
                    NotchQuickActionAddMenu(settings: settings, placement: placement)
                }
            }

            ForEach(settings.actions(at: placement)) { action in
                quickActionRow(action, placement: placement)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quickActionRow(
        _ action: NotchQuickAction,
        placement: NotchQuickActionPlacement
    ) -> some View {
        let actions = settings.actions(at: placement)
        let index = actions.firstIndex(where: { $0.id == action.id }) ?? 0
        return HStack(spacing: 6) {
            Image(systemName: action.iconName)
                .frame(width: 17)
                .foregroundStyle(NotchPalette.accent)
            TextField(action.action.title, text: Binding(
                get: { settings.quickActions.first(where: { $0.id == action.id })?.customTitle ?? "" },
                set: { settings.rename(action.action, to: $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 55)
            Button {
                settings.move(action.action, by: -1)
            } label: {
                Image(systemName: "arrow.up")
            }
            .disabled(index == 0)
            .help("Переместить выше")
            Button {
                settings.move(action.action, by: 1)
            } label: {
                Image(systemName: "arrow.down")
            }
            .disabled(index == actions.count - 1)
            .help("Переместить ниже")
            Menu {
                ForEach(NotchQuickActionPlacement.allCases) { destination in
                    Button(destination.title) {
                        settings.move(action.action, to: destination)
                    }
                    .disabled(destination == placement || settings.actions(at: destination).count >= destination.capacity)
                }
                Divider()
                Button("Удалить кнопку", role: .destructive) {
                    settings.remove(action.action)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .help("Изменить расположение или удалить")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12, weight: .medium))
    }

    private func dimensionSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        unit: String
    ) -> some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text("\(Int(value.wrappedValue.rounded())) \(unit)")
                    .foregroundStyle(NotchPalette.secondary)
                    .monospacedDigit()
            }
            Slider(value: Binding(
                get: { value.wrappedValue },
                set: { value.wrappedValue = $0.rounded() }
            ), in: range)
                .accessibilityLabel(title)
                .accessibilityValue("\(Int(value.wrappedValue.rounded())) \(unit)")
        }
    }

    private var expandedWidthBinding: Binding<Double> {
        Binding(get: { settings.expandedWidth }, set: { settings.expandedWidth = $0 })
    }

    private var maxExpandedHeightBinding: Binding<Double> {
        Binding(get: { settings.maxExpandedHeight }, set: { settings.maxExpandedHeight = $0 })
    }
}
