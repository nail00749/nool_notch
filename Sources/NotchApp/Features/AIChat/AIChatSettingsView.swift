import SwiftUI

struct AIChatSettingsView: View {
    @ObservedObject var store: AIChatStore

    var body: some View {
        GroupBox("AI-чат") {
            VStack(alignment: .leading, spacing: 12) {
                Text("Apple Intelligence и Ollama работают на Mac. Codex и Claude используют вход в установленных CLI и отправляют сообщения своим сервисам.")
                    .font(.caption).foregroundStyle(NotchPalette.secondary)
                Toggle("Подключить Codex CLI", isOn: $store.codexEnabled)
                Toggle("Подключить Claude CLI", isOn: $store.claudeEnabled)
                ForEach(AIChatProviderID.allCases) { provider in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(provider.title).font(.system(size: 12, weight: .medium))
                            if store.checking.contains(provider) { ProgressView().controlSize(.mini) }
                        }
                        Text(store.statuses[provider]?.message ?? "Нажмите «Проверить подключения».")
                            .font(.caption).foregroundStyle(NotchPalette.secondary)
                    }
                }
                Button("Проверить подключения", action: store.refreshAvailability)
                Text("Для Ollama запустите локальный сервер на 127.0.0.1:11434. NooL App показывает установленные локальные модели и не скачивает их автоматически.")
                    .font(.caption).foregroundStyle(NotchPalette.secondary)
                Text("Для входа используйте установленный CLI: codex login или claude auth login. NooL App не сохраняет их ключи и не меняет конфиги.")
                    .font(.caption).foregroundStyle(NotchPalette.secondary).textSelection(.enabled)
            }.padding(8)
        }
        .onAppear { store.refreshAvailability() }
    }
}
