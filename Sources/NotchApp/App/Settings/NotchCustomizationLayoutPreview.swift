import SwiftUI

struct NotchCustomizationLayoutPreview: View {
    @ObservedObject var settings: NotchCustomizationSettings

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 16) {
                previewColumn(.leading)
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Color.black)
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text("NooL App").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Image(systemName: "ellipsis").foregroundStyle(.white.opacity(0.5))
                        }
                        HStack(spacing: 12) {
                            Image(systemName: "music.note")
                                .font(.system(size: 24))
                                .frame(width: 54, height: 58)
                                .background(.black, in: RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Твоя музыка здесь").font(.system(size: 12, weight: .semibold))
                                Text("Трек и управление воспроизведением")
                                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.white)
                    .padding(20)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .overlay {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(settings.showsOutline ? NotchPalette.accent : .clear, lineWidth: 1.5)
                }
                previewColumn(.trailing)
            }
            previewBottomRow
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 18))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Предпросмотр макета чёлки")
    }

    private var previewBottomRow: some View {
        HStack(spacing: 8) {
            ForEach(settings.actions(at: .bottom)) { action in
                previewAction(action)
            }
            if settings.actions(at: .bottom).count < NotchQuickActionPlacement.bottom.capacity {
                NotchQuickActionAddMenu(settings: settings, placement: .bottom)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 36)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Кнопки под чёлкой")
    }

    private func previewAction(_ action: NotchQuickAction) -> some View {
        Image(systemName: action.iconName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(Color.black, in: Circle())
            .overlay { Circle().stroke(.white.opacity(0.14), lineWidth: 1) }
            .help(action.title)
            .accessibilityLabel(action.title)
    }

    private func previewColumn(_ placement: NotchQuickActionPlacement) -> some View {
        VStack(spacing: 8) {
            ForEach(settings.actions(at: placement)) { action in
                previewAction(action)
            }
            if settings.actions(at: placement).count < placement.capacity {
                NotchQuickActionAddMenu(settings: settings, placement: placement)
            }
        }
        .frame(width: 38)
    }
}

struct NotchQuickActionAddMenu: View {
    @ObservedObject var settings: NotchCustomizationSettings
    let placement: NotchQuickActionPlacement

    var body: some View {
        Menu {
            ForEach(NotchQuickActionID.allCases.filter {
                settings.canAdd($0, at: placement)
            }) { action in
                Button(action.title, systemImage: action.iconName) {
                    settings.add(action, at: placement)
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 34, height: 34)
                .background(.clear, in: Circle())
                .overlay {
                    Circle().strokeBorder(
                        NotchPalette.accent.opacity(0.65),
                        style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])
                    )
                }
                .contentShape(Circle())
        }
        .menuStyle(.borderlessButton)
        .help("Добавить действие \(placement.title.lowercased())")
        .menuIndicator(.hidden)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel("Добавить кнопку \(placement.title.lowercased())")
    }
}
