import SwiftUI

struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    let content: Content

    init(title: String, icon: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(NotchPalette.text.opacity(0.7))
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(.primary.opacity(0.10), lineWidth: 1)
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
            Text(title).foregroundStyle(NotchPalette.text.opacity(0.45))
            Spacer(minLength: 12)
            Text(value)
                .foregroundStyle(NotchPalette.text.opacity(0.82))
                .lineLimit(1)
                .monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            if showsDivider {
                Rectangle().fill(NotchPalette.text.opacity(0.06)).frame(height: 1)
            }
        }
    }
}

struct SettingsActionButton: View {
    let title: String
    let icon: String
    var isAccent = false
    let action: () -> Void

    var body: some View {
        Group {
            if isAccent {
                Button(action: action) {
                    actionLabel
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(action: action) {
                    actionLabel
                }
                .buttonStyle(.bordered)
            }
        }
        .tint(isAccent ? NotchPalette.accent : NotchPalette.secondary)
    }

    private var actionLabel: some View {
        Label(title, systemImage: icon)
            .font(.system(size: 11, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 40)
    }
}

struct CodeReviewIntegrationRow: View {
    let status: CodeReviewIntegrationStatus
    let onSetup: (String?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Image(systemName: status.provider == .github ? "chevron.left.forwardslash.chevron.right" : "arrow.triangle.branch")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .frame(width: 28, height: 28)
                    .background(statusColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                VStack(alignment: .leading, spacing: 1) {
                    Text(status.provider.rawValue)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchPalette.text.opacity(0.84))
                    Text(statusText)
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(0.35)
                        .foregroundStyle(statusColor)
                }

                Spacer(minLength: 6)

                Text(status.cliName)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundStyle(NotchPalette.secondary)
                    .padding(.horizontal, 7)
                    .frame(minHeight: 24)
                    .background(.secondary.opacity(0.10), in: Capsule())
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
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(NotchPalette.text.opacity(0.58))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        if host.isAuthenticated {
                            Text("Подключено")
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(Color.signalMint)
                        } else {
                            setupButton(title: "Подключить", host: host.host)
                                .frame(width: 112)
                        }
                    }
                    .padding(.leading, 37)
                    .frame(minHeight: 40)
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
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(NotchPalette.accent)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(
                NotchPalette.accent.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(NotchButtonStyle())
    }
}
