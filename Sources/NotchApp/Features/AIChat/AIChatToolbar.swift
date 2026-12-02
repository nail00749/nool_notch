import SwiftUI

struct AIChatToolbar: View {
    @ObservedObject var store: AIChatStore
    @ObservedObject var selection: LauncherTextSelection
    @Binding var showsHistory: Bool
    let focusComposer: () -> Void
    let openSettings: () -> Void
    let requestSelectionAccess: () -> Void

    private var modelTitle: String {
        store.selectedModels.first { $0.id == store.selectedModelID }?.title ?? "Выбрать модель"
    }
    private var checking: Bool { store.checking.contains(store.selectedProvider) }

    var body: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(AIChatProviderID.allCases) { provider in
                    Button {
                        store.selectProvider(provider)
                        focusComposer()
                    } label: {
                        if store.selectedProvider == provider {
                            Label(provider.title, systemImage: "checkmark")
                        } else {
                            Text(provider.title)
                        }
                    }
                }
                Divider()
                Button("Настройки подключений", action: openSettings)
            } label: {
                HStack(spacing: 8) {
                    AIChatProviderIcon(provider: store.selectedProvider, size: 18)
                    Text(store.selectedProvider.chatTitle).font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(NotchPalette.secondary)
                }
                .padding(.horizontal, 11).frame(height: 36)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .padding(.horizontal, 9).frame(height: 36)
            .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("Провайдер: \(store.selectedProvider.title)")
            .help("Выбрать провайдера. Смена начнёт новый чат.")

            if !store.selectedModels.isEmpty && (store.selectedProvider != .apple || store.selectedModels.count > 1) {
                Menu {
                    ForEach(store.selectedModels) { model in
                        Button {
                            store.selectModel(model.id)
                            focusComposer()
                        } label: {
                            if store.selectedModelID == model.id {
                                Label(model.title + (model.supportsImages ? " · Фото" : ""), systemImage: "checkmark")
                            } else {
                                Text(model.title + (model.supportsImages ? " · Фото" : ""))
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(modelTitle).font(.system(size: 11)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                    }
                    .foregroundStyle(NotchPalette.secondary)
                    .padding(.horizontal, 8).frame(height: 36)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .frame(maxWidth: 205, alignment: .leading)
                .accessibilityLabel("Модель: \(modelTitle)")
                .help("Выбрать модель. Смена начнёт новый чат.")
            }
            if checking { ProgressView().controlSize(.mini).padding(.leading, 2) }
            Spacer(minLength: 4)
            selectionMenu
            Button { showsHistory.toggle() } label: {
                Image(systemName: showsHistory ? "bubble.left" : "clock.arrow.circlepath").frame(width: 40, height: 40)
            }
            .buttonStyle(AIChatQuietButtonStyle()).help(showsHistory ? "Вернуться в чат" : "История чатов")
            .accessibilityLabel(showsHistory ? "Вернуться в чат" : "История чатов")
            Button {
                store.newChat()
                showsHistory = false
                focusComposer()
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 15, weight: .regular))
                    .frame(width: 40, height: 40).contentShape(RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(AIChatQuietButtonStyle()).help("Новый чат")
            .accessibilityLabel("Новый чат")
        }
        .padding(.horizontal, 18).padding(.vertical, 5)
    }

    private var selectionMenu: some View {
        Menu {
            if let text = selection.text {
                Text(String(text.prefix(80))).lineLimit(2)
                Divider()
                ForEach(LauncherTextAction.allCases) { action in
                    Button(action.title) {
                        store.newChat()
                        showsHistory = false
                        store.draft = action.prompt(text)
                        focusComposer()
                    }.disabled(store.isStreaming)
                }
            } else {
                Text(selection.isReading ? "Читаю выделение…" : selection.message)
                if selection.needsPermission {
                    Button("Разрешить доступ к выделению", action: requestSelectionAccess)
                }
            }
        } label: {
            Image(systemName: "text.cursor")
                .foregroundStyle(selection.text == nil ? NotchPalette.secondary : NotchPalette.accent)
                .frame(width: 36, height: 40)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("AI-действия над выделенным текстом")
        .accessibilityLabel("Действия над выделением")
    }
}
