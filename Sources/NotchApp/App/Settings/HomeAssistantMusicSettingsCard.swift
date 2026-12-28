import SwiftUI

struct HomeAssistantMusicSettingsCard: View {
    @ObservedObject var store: HomeAssistantMediaStore
    @State private var urlInput: String = ""
    @State private var tokenInput: String = ""
    @State private var didInitialize = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    var body: some View {
        SettingsCard(title: "Home Assistant / Music Assistant", icon: "hifispeaker.2") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text(store.connectionStatus.displayText)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(statusColor)
                    Spacer()
                    if store.hasSavedToken {
                        Text("Токен в Keychain")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Адрес Home Assistant")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    TextField("http://homeassistant.local:8123", text: $urlInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))

                    Text("Long-Lived Access Token")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    SecureField(
                        store.hasSavedToken ? "Сохранён в Keychain (оставьте пустым, чтобы не менять)" : "Вставьте токен из профиля HA",
                        text: $tokenInput
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12))
                }

                HStack(spacing: 8) {
                    SettingsActionButton(
                        title: store.isBusy ? "Подключение…" : (store.isConfigured ? "Сохранить и обновить" : "Подключить"),
                        icon: "bolt.horizontal.fill",
                        isAccent: true
                    ) {
                        Task { await connect() }
                    }
                    .disabled(store.isBusy)

                    if store.isConfigured {
                        SettingsActionButton(
                            title: "Обновить плееры",
                            icon: "arrow.clockwise"
                        ) {
                            Task { await store.refreshPlayers() }
                        }
                        .disabled(store.isBusy)

                        SettingsActionButton(
                            title: "Отключить",
                            icon: "xmark"
                        ) {
                            store.disconnect()
                            urlInput = ""
                            tokenInput = ""
                            feedbackMessage = nil
                        }
                    }
                }

                if let feedbackMessage {
                    Text(feedbackMessage)
                        .font(.system(size: 11))
                        .foregroundStyle(feedbackIsError ? Color.orange : Color.green)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !store.availablePlayers.isEmpty {
                    Divider().opacity(0.25)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Плееры в переключателе Дока и Чёлки")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Выберите колонки (например, Яндекс Станцию), чтобы управлять ими и отправлять треки без смены системного звука Mac.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        VStack(spacing: 4) {
                            ForEach(store.availablePlayers) { player in
                                playerRow(player)
                            }
                        }
                    }

                    Divider().opacity(0.25)

                    Toggle("Ставить Mac на паузу при отправке трека на колонку", isOn: $store.pauseMacOnHandoff)
                        .font(.system(size: 11.5))
                    Toggle("Включать радио-режим (Music Assistant) после трека", isOn: $store.radioModeOnHandoff)
                        .font(.system(size: 11.5))
                    Toggle("Перехватывать системные Play / Next / Prev для выбранной колонки", isOn: $store.commandMediaKeysEnabled)
                        .font(.system(size: 11.5))
                    if store.commandMediaKeysEnabled && store.isUsingHomeAssistantTarget && !store.isMediaKeyInterceptorActive {
                        Text("Для перехвата медиа-клавиш требуется разрешение Универсальный доступ (Accessibility).")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Подключите Home Assistant, чтобы выбрать Яндекс Станцию и другие media_player устройства. Звук браузера на Mac останется локальным.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onAppear {
            if !didInitialize {
                urlInput = store.baseURLString
                didInitialize = true
            }
        }
    }

    private func playerRow(_ player: HomeAssistantPlayerState) -> some View {
        let enabled = store.isPlayerEnabled(player.entityId)
        return Button {
            store.togglePlayerEnabled(player.entityId)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(enabled ? NotchPalette.accent : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(player.friendlyName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                        if player.isMusicAssistantPlayer {
                            Text("MA")
                                .font(.system(size: 8.5, weight: .bold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(NotchPalette.accent.opacity(0.22), in: Capsule())
                                .foregroundStyle(NotchPalette.accent)
                        } else if store.availablePlayers.contains(where: \.isMusicAssistantPlayer) {
                            Text("без MA")
                                .font(.system(size: 8.5, weight: .semibold))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.orange.opacity(0.18), in: Capsule())
                                .foregroundStyle(Color.orange)
                        }
                    }
                    Text("\(player.entityId) · \(player.stateDisplayText)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                enabled ? NotchPalette.accent.opacity(0.1) : Color.white.opacity(0.03),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var statusColor: Color {
        switch store.connectionStatus {
        case .connected: .green
        case .connecting: .orange
        case .failed: .red
        case .disconnected: .secondary
        }
    }

    private func connect() async {
        feedbackMessage = nil
        let result = await store.connect(baseURLText: urlInput, tokenText: tokenInput)
        switch result {
        case .success(let players):
            tokenInput = ""
            feedbackIsError = false
            feedbackMessage = "Подключено. Найдено плееров: \(players.count)."
        case .failure(let error):
            feedbackIsError = true
            feedbackMessage = error.localizedDescription
        }
    }
}
