import AppKit
import SwiftUI

struct AIChatMessageList: View {
    @ObservedObject var store: AIChatStore
    let pasteResponse: ((String) -> Void)?

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(store.messages) { message in
                            AIChatMessageRow(
                                message: message,
                                provider: store.selectedProvider,
                                paste: pasteResponse
                            )
                            .id(message.id)
                        }
                        Color.clear.frame(height: 1).id("chat-bottom")
                    }
                    .frame(width: max(0, geometry.size.width - 44), alignment: .leading)
                    .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 10)
                }
                .onChange(of: store.messages.last?.text) { _, _ in proxy.scrollTo("chat-bottom", anchor: .bottom) }
                .onChange(of: store.messages.count) { _, _ in proxy.scrollTo("chat-bottom", anchor: .bottom) }
                .onAppear { proxy.scrollTo("chat-bottom", anchor: .bottom) }
            }
        }
    }
}

private struct AIChatMessageRow: View {
    let message: AIChatMessage
    let provider: AIChatProviderID
    let paste: ((String) -> Void)?
    @State private var copied = false
    @State private var resetCopyTask: Task<Void, Never>?

    var body: some View {
        Group {
            if message.role == .user {
                HStack {
                    Spacer(minLength: 64)
                    VStack(alignment: .leading, spacing: 8) {
                        if !message.attachments.isEmpty {
                            AIChatAttachmentStrip(attachments: message.attachments, remove: nil)
                        }
                        Text(verbatim: message.text)
                            .font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 15).padding(.vertical, 11)
                    .background(NotchPalette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }
                .accessibilityLabel("Вы: \(message.text)")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        AIChatProviderIcon(provider: provider, size: 17)
                        Text(provider.chatTitle).font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(NotchPalette.secondary)
                        if message.state == .streaming { ProgressView().controlSize(.mini) }
                        Spacer()
                        if !message.text.isEmpty {
                            if message.state == .complete, let paste {
                                Button { paste(message.text) } label: {
                                    Image(systemName: "arrow.uturn.backward").frame(width: 40, height: 40)
                                }
                                .buttonStyle(AIChatQuietButtonStyle())
                                .help("Заменить выделенный текст ответом")
                                .accessibilityLabel("Вставить ответ вместо выделения")
                            }
                            Button(action: copy) {
                                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 12))
                                    .foregroundStyle(copied ? NotchPalette.accent : NotchPalette.secondary)
                                    .frame(width: 40, height: 40)
                            }
                            .buttonStyle(AIChatQuietButtonStyle())
                            .help(copied ? "Скопировано" : "Скопировать ответ")
                            .accessibilityLabel(copied ? "Скопировано" : "Скопировать ответ")
                        }
                    }.frame(height: 40)
                    if message.text.isEmpty && message.state == .streaming {
                        Text("Готовлю ответ…").font(.system(size: 13)).foregroundStyle(NotchPalette.secondary)
                            .padding(.top, 5)
                    } else {
                        Text(LocalizedStringKey(message.text))
                            .font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .tint(NotchPalette.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if message.state == .interrupted || message.state == .failed {
                        Label("Ответ не завершён", systemImage: "pause.circle")
                            .font(.system(size: 10)).foregroundStyle(NotchPalette.secondary).padding(.top, 6)
                    }
                }
            }
        }
        .onDisappear { resetCopyTask?.cancel() }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.setString(message.text, forType: .string) else { return }
        copied = true
        resetCopyTask?.cancel()
        resetCopyTask = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            copied = false
        }
    }
}
