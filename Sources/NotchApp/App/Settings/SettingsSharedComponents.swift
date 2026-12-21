import SwiftUI

struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    @Environment(\.colorScheme) private var colorScheme

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(NotchPalette.accent)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(NotchPalette.text.opacity(0.88))
            }

            content
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }
}

struct DiagnosticRow: View {
    let title: String
    let value: String
    var isHealthy: Bool?
    var showsDivider = true

    var body: some View {
        HStack(spacing: 8) {
            if let isHealthy {
                Circle()
                    .fill(isHealthy ? Color.signalMint : Color.signalAmber)
                    .frame(width: 6, height: 6)
            }
            Text(title)
                .foregroundStyle(NotchPalette.secondary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(NotchPalette.text)
                .lineLimit(1)
                .monospacedDigit()
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle()
                    .fill(NotchPalette.separator)
                    .frame(height: 1)
                    .allowsHitTesting(false)
            }
        }
    }
}

struct SettingsActionButton: View {
    let title: String
    let icon: String
    var isAccent = false
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isAccent ? Color.black.opacity(0.88) : NotchPalette.text)
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.horizontal, 10)
                .background(
                    isAccent
                        ? NotchPalette.accent.opacity(isHovered ? 0.90 : 1)
                        : (isHovered ? NotchPalette.raisedHover : NotchPalette.raised),
                    in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                )
                .overlay {
                    if !isAccent {
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle())
        .onHover { isHovered = $0 }
    }
}

struct CodeReviewIntegrationRow: View {
    let status: CodeReviewIntegrationStatus
    let onSetup: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: status.provider == .github ? "chevron.left.forwardslash.chevron.right" : "arrow.triangle.branch")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 28, height: 28)
                    .background(statusColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(status.provider.rawValue)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(NotchPalette.text)
                    Text(statusText)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(0.35)
                        .foregroundStyle(statusColor)
                }

                Spacer(minLength: 6)

                Text(status.cliName)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(NotchPalette.secondary)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 22)
                    .background(NotchPalette.raised, in: Capsule())
            }

            if status.isInstalled == false {
                setupButton(title: "Установить \(status.cliName)", host: nil)
            } else if status.hosts.isEmpty {
                Text("Открой AI-сессию в GitLab-репозитории — NooL App сам добавит его хост из remote.")
                    .settingsHintStyle()
                    .padding(.leading, 37)
            } else {
                ForEach(status.hosts) { host in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(host.isAuthenticated ? Color.signalMint : Color.signalAmber)
                            .frame(width: 6, height: 6)
                        Text(host.host)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(NotchPalette.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        if host.isAuthenticated {
                            Text("Подключено")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.signalMint)
                        } else {
                            setupButton(title: "Подключить", host: host.host)
                                .frame(width: 112)
                        }
                    }
                    .padding(.leading, 37)
                    .frame(minHeight: 32)
                }
            }
        }
        .padding(.vertical, 3)
    }

    private var statusColor: Color {
        if status.isInstalled == false { return .signalCoral }
        if status.hosts.isEmpty || status.isReady == false { return .signalAmber }
        return .signalMint
    }

    private var statusText: String {
        if status.isInstalled == false { return "НЕ УСТАНОВЛЕН" }
        if status.hosts.isEmpty { return "ЖДЁТ РЕПОЗИТОРИЙ" }
        return status.isReady ? "ГОТОВ" : "НУЖЕН ВХОД"
    }

    private func setupButton(title: String, host: String?) -> some View {
        Button { onSetup(host) } label: {
            Label(
                title,
                systemImage: status.isInstalled ? "key.horizontal" : "arrow.down.circle"
            )
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(NotchPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(
                NotchPalette.accentSurface,
                in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                    .strokeBorder(NotchPalette.accentBorder, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(NotchButtonStyle())
    }
}
