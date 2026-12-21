import AppKit
import NotchCore
import SwiftUI

struct NotchLimitsSettingsSection: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        VStack(spacing: 12) {
            QuotaWidgetSettingsCard()
            if let alerts = model.quotaAlerts {
                QuotaAlertsSettingsCard(
                    controller: alerts,
                    providers: model.orderedQuotaProviders.map { (id: $0.id, name: $0.displayName) }
                )
            }
            NotchLimitsDisplayCard(model: model)

            SettingsCard(title: "Провайдеры", icon: "point.3.connected.trianglepath.dotted") {
                VStack(spacing: 0) {
                    ForEach(Array(model.orderedQuotaProviders.enumerated()), id: \.element.id) { index, provider in
                        NotchQuotaProviderRow(model: model, provider: provider, index: index)

                        if index < model.orderedQuotaProviders.count - 1 {
                            Divider().overlay(NotchPalette.text.opacity(0.06))
                        }
                    }

                    SettingsActionButton(
                        title: "Обновить все",
                        icon: "arrow.clockwise",
                        action: model.refreshAllQuotaProviders
                    )
                    .padding(.top, 12)
                }
            }
        }
    }
}

private struct NotchQuotaProviderRow: View {
    @ObservedObject var model: NotchViewModel
    let provider: any QuotaProvider
    let index: Int

    var body: some View {
        let isVisible = model.hiddenQuotaProviderIDs.contains(provider.id) == false
        let snapshot = model.snapshot(for: provider.id)

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Circle()
                    .fill(quotaStatusColor(snapshot?.connection))
                    .frame(width: 6, height: 6)

                QuotaProviderBrandIcon(
                    providerID: provider.id,
                    size: 13,
                    color: isVisible ? NotchPalette.text.opacity(0.68) : NotchPalette.text.opacity(0.26)
                )
                .frame(width: 17)

                VStack(alignment: .leading, spacing: 1) {
                    Text(provider.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isVisible ? NotchPalette.text.opacity(0.84) : NotchPalette.text.opacity(0.34))
                    Text(snapshot?.connection.label ?? "ОЖИДАНИЕ")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                        .tracking(0.4)
                        .foregroundStyle(quotaStatusColor(snapshot?.connection))
                }

                Spacer(minLength: 4)

                Button {
                    model.moveQuotaProvider(provider.id, by: -1)
                } label: {
                    Image(systemName: "chevron.up").frame(width: 34, height: 34)
                }
                .buttonStyle(NotchButtonStyle())
                .disabled(index == 0)
                .accessibilityLabel("Переместить \(provider.displayName) выше")

                Button {
                    model.moveQuotaProvider(provider.id, by: 1)
                } label: {
                    Image(systemName: "chevron.down").frame(width: 34, height: 34)
                }
                .buttonStyle(NotchButtonStyle())
                .disabled(index == model.orderedQuotaProviders.count - 1)
                .accessibilityLabel("Переместить \(provider.displayName) ниже")

                Toggle(
                    "",
                    isOn: Binding(
                        get: { model.hiddenQuotaProviderIDs.contains(provider.id) == false },
                        set: { model.setQuotaProviderVisible(provider.id, isVisible: $0) }
                    )
                )
                .labelsHidden()
                .disabled(isVisible && model.canHideQuotaProvider(provider.id) == false)
                .accessibilityLabel("Показывать \(provider.displayName)")
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(snapshot?.message ?? "Нет данных")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(NotchPalette.text.opacity(0.35))
                    .lineLimit(2)
                    .help(snapshot?.message ?? "Нет данных")

                Spacer(minLength: 6)

                if snapshot?.connection == .requiresAuthentication {
                    if model.canBeginAuthentication(for: provider.id) {
                        Button("Войти") {
                            model.beginAuthentication(for: provider.id)
                        }
                        .foregroundStyle(NotchPalette.accent)
                        .buttonStyle(NotchButtonStyle())
                    }
                } else {
                    if model.canBeginAuthentication(for: provider.id) {
                        Button("Сменить") {
                            model.switchAccount(for: provider.id)
                        }
                        .foregroundStyle(NotchPalette.accent)
                        .buttonStyle(NotchButtonStyle())
                        .help("Сменить аккаунт \(provider.displayName)")
                    }
                    if model.canSignOut(for: provider.id) {
                        Button("Выйти") {
                            model.signOut(for: provider.id)
                        }
                        .foregroundStyle(Color.signalCoral)
                        .buttonStyle(NotchButtonStyle())
                        .help("Выйти из аккаунта \(provider.displayName)")
                    }
                }

                if let sourceURL = snapshot?.sourceURL ?? provider.sourceURL {
                    Button("Открыть") {
                        NSWorkspace.shared.open(sourceURL)
                    }
                    .foregroundStyle(NotchPalette.secondary)
                    .buttonStyle(NotchButtonStyle())
                }
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.leading, 31)
        }
        .padding(.vertical, 7)
    }

    private func quotaStatusColor(_ connection: ProviderConnectionState?) -> Color {
        switch connection {
        case .live:
            Color.signalMint
        case .stale, .requiresAuthentication:
            Color.signalAmber
        case .unavailable, nil:
            NotchPalette.text.opacity(0.28)
        }
    }
}
