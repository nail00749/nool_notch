import SwiftUI

struct MirrorView: View {
    @ObservedObject var controller: MirrorSessionController
    let isExpandedSize: Bool
    let onToggleSize: () -> Void
    let onClose: () -> Void

    @State private var isHovered = false

    private var showsControls: Bool {
        isHovered || controller.state != .running
    }

    var body: some View {
        ZStack {
            Color.black

            if controller.state == .running {
                MirrorPreviewView(
                    session: controller.captureSession,
                    isMirrored: controller.isMirrored
                )
            } else {
                statusOverlay
            }

            controlsOverlay
                .opacity(showsControls ? 1 : 0)
                .animation(.easeOut(duration: 0.16), value: showsControls)
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(ObsidianTheme.borderGradient, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { isHovered = $0 }
        .preferredColorScheme(.dark)
    }

    private var controlsOverlay: some View {
        VStack {
            HStack(spacing: 6) {
                cameraBadge
                Spacer()

                if controller.state == .running {
                    MirrorOverlayButton(
                        icon: "arrow.left.and.right",
                        label: controller.isMirrored ? "Зеркально (нажмите, чтобы отразить)" : "Как видят другие (нажмите для зеркала)",
                        isHighlighted: !controller.isMirrored,
                        action: controller.toggleMirrored
                    )
                }

                MirrorOverlayButton(
                    icon: isExpandedSize ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: isExpandedSize ? "Компактный размер" : "Увеличить окно",
                    action: onToggleSize
                )

                MirrorOverlayButton(
                    icon: "xmark",
                    label: "Закрыть зеркало (Esc)",
                    action: onClose
                )
            }
            .padding(10)

            Spacer()

            if controller.state == .running, !controller.isMirrored {
                Text("Как видят другие")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(ObsidianTheme.mint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.black.opacity(0.62), in: Capsule())
                    .overlay { Capsule().strokeBorder(ObsidianTheme.mintBorder, lineWidth: 0.75) }
                    .padding(.bottom, 10)
            }
        }
    }

    @ViewBuilder
    private var cameraBadge: some View {
        let activeName = controller.cameras.first(where: { $0.id == controller.selectedCameraID })?.name ?? "Зеркало"
        if controller.cameras.count > 1 {
            Menu {
                ForEach(controller.cameras) { camera in
                    Button {
                        controller.selectCamera(id: camera.id)
                    } label: {
                        if camera.id == controller.selectedCameraID {
                            Label(camera.name, systemImage: "checkmark")
                        } else {
                            Text(camera.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "web.camera")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(ObsidianTheme.mint)
                    Text(activeName)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ObsidianTheme.textPrimary)
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(ObsidianTheme.textSecondary)
                }
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(.black.opacity(0.58), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75) }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Выбрать камеру")
        } else {
            HStack(spacing: 5) {
                Image(systemName: "web.camera")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(ObsidianTheme.mint)
                Text(activeName)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(.black.opacity(0.58), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75) }
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        VStack(spacing: 10) {
            switch controller.state {
            case .idle, .loading:
                ProgressView()
                    .controlSize(.regular)
                Text("Включаем камеру…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(ObsidianTheme.textSecondary)
            case .permissionDenied:
                Image(systemName: "video.slash")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                Text("Нет доступа к камере")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                Text("Разрешите доступ для NooL App в Системных настройках.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 250)
                Button("Открыть настройки", action: controller.openCameraPrivacySettings)
                    .buttonStyle(.borderedProminent)
                    .tint(ObsidianTheme.mint)
                    .foregroundStyle(.black)
                    .controlSize(.small)
            case .noCamera:
                Image(systemName: "web.camera")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                Text("Камера не найдена")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                Text("Подключите веб-камеру и попробуйте снова.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                    .multilineTextAlignment(.center)
                Button("Повторить", action: controller.start)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 24, weight: .light))
                    .foregroundStyle(Color.signalAmber)
                Text("Не удалось открыть камеру")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                Text(message)
                    .font(.system(size: 11))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 260)
                Button("Повторить", action: controller.start)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            case .running:
                EmptyView()
            }
        }
        .padding(20)
    }
}

private struct MirrorOverlayButton: View {
    let icon: String
    let label: String
    var isHighlighted = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    isHighlighted
                        ? ObsidianTheme.mint
                        : (isHovered ? ObsidianTheme.textPrimary : ObsidianTheme.textSecondary)
                )
                .frame(width: 26, height: 26)
                .background(
                    isHighlighted
                        ? ObsidianTheme.mintSurface
                        : Color.black.opacity(isHovered ? 0.76 : 0.58),
                    in: Circle()
                )
                .overlay {
                    Circle().strokeBorder(
                        isHighlighted ? ObsidianTheme.mintBorder : Color.white.opacity(0.16),
                        lineWidth: 0.75
                    )
                }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}
