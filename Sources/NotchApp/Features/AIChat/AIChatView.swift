import AppKit
import SwiftUI

struct AIChatView: View {
    @ObservedObject var store: AIChatStore
    @ObservedObject var selection: LauncherTextSelection
    let close: () -> Void
    let cycle: (Bool) -> Void
    let focusComposer: () -> Void
    let openSettings: () -> Void
    let requestSelectionAccess: () -> Void
    let pasteResponse: (String) -> Void
    let chooseAttachments: () -> Void
    @State private var showsHistory = false
    @State private var dropTargeted = false
    @State private var composerHeight: CGFloat = 52
    @State private var composerFocused = false

    private var unavailable: Bool { store.selectedStatus?.isAvailable == false }

    var body: some View {
        VStack(spacing: 0) {
            AIChatToolbar(
                store: store,
                selection: selection,
                showsHistory: $showsHistory,
                focusComposer: focusComposer,
                openSettings: openSettings,
                requestSelectionAccess: requestSelectionAccess
            )
            if showsHistory {
                AIChatHistoryView(store: store) { _ in
                    showsHistory = false
                    focusComposer()
                }
            } else if store.messages.isEmpty {
                GeometryReader { geometry in
                    ScrollView {
                        Group {
                            if store.draftAttachments.isEmpty { welcome }
                            else {
                                VStack(spacing: 5) {
                                    Text("Материалы добавлены").font(.system(size: 15, weight: .medium))
                                    Text("Добавьте вопрос или отправьте вложения для разбора.")
                                        .font(.system(size: 11)).foregroundStyle(NotchPalette.secondary)
                                }.padding(12)
                            }
                        }.frame(maxWidth: .infinity)
                            .frame(minHeight: geometry.size.height)
                    }
                }
            } else {
                AIChatMessageList(
                    store: store,
                    pasteResponse: selection.text == nil ? nil : pasteResponse
                )
            }
            if !showsHistory, let error = store.errorMessage {
                notice(error, isError: true)
            } else if !showsHistory, let error = store.historyError {
                notice(error, isError: true)
            } else if !showsHistory, let issue = store.attachmentIssue {
                notice(issue, isError: false)
            } else if !showsHistory && unavailable && !store.messages.isEmpty {
                notice(store.selectedStatus?.message ?? "Подключение недоступно.", isError: false)
            }
            if !showsHistory {
                AIChatComposerSection(
                    store: store,
                    composerHeight: $composerHeight,
                    composerFocused: $composerFocused,
                    close: close,
                    cycle: cycle,
                    chooseAttachments: chooseAttachments
                )
            }
        }
        .onAppear { store.refreshAvailability(); focusComposer() }
        .dropDestination(for: URL.self) { urls, _ in
            guard !store.isStreaming, !store.isImportingAttachments, !urls.isEmpty else { return false }
            showsHistory = false
            store.importAttachments(urls)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16).strokeBorder(NotchPalette.accent, style: StrokeStyle(lineWidth: 2, dash: [7]))
                    .background(NotchPalette.accent.opacity(0.08)).allowsHitTesting(false)
            }
        }
        .onChange(of: showsHistory) { _, visible in
            if !visible {
                Task { @MainActor in
                    await Task.yield()
                    focusComposer()
                }
            }
        }
    }

    private var welcome: some View {
        VStack(spacing: 11) {
            AIChatProviderIcon(provider: store.selectedProvider, size: 24)
                .frame(width: 46, height: 46)
                .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 12))
            VStack(spacing: 6) {
                Text(unavailable ? "Подключите модель" : "С чего начнём?")
                    .font(.system(size: 21, weight: .medium))
                Text(unavailable ? (store.selectedStatus?.message ?? "") :
                        "Задайте вопрос, разберите идею или поработайте с текстом.")
                    .font(.system(size: 12)).foregroundStyle(NotchPalette.secondary)
                    .multilineTextAlignment(.center).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 395)
            }
            if unavailable {
                HStack(spacing: 8) {
                    Button("Открыть настройки", action: openSettings)
                        .buttonStyle(AIChatSuggestionStyle())
                    Button(action: store.refreshAvailability) {
                        Image(systemName: "arrow.clockwise").frame(width: 40, height: 40)
                    }
                    .buttonStyle(AIChatQuietButtonStyle()).help("Проверить подключение")
                    .accessibilityLabel("Проверить подключение")
                }
            } else if store.draft.isEmpty {
                HStack(spacing: 8) {
                    suggestion("Разобрать идею", icon: "lightbulb",
                               draft: "Помоги разобрать идею: ")
                    suggestion("Улучшить текст", icon: "text.alignleft",
                               draft: "Помоги улучшить этот текст: ")
                }
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 14)
    }

    private func suggestion(_ title: String, icon: String, draft: String) -> some View {
        Button {
            store.draft = draft
            focusComposer()
        } label: {
            Label(title, systemImage: icon).font(.system(size: 11, weight: .medium))
        }
        .buttonStyle(AIChatSuggestionStyle())
        .disabled(!store.draft.isEmpty || store.isStreaming)
        .help("Добавить начало сообщения")
    }

    private func notice(_ message: String, isError: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isError ? "exclamationmark.circle" : "info.circle")
                .font(.system(size: 12)).padding(.top, 1)
            Text(message).font(.system(size: 11)).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isError ? Color(nsColor: .systemRed) : NotchPalette.secondary)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background((isError ? Color(nsColor: .systemRed) : NotchPalette.secondary).opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 18).padding(.bottom, 8)
    }
}
