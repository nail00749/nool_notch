import AppKit
import SwiftUI

struct AIChatComposerSection: View {
    @ObservedObject var store: AIChatStore
    @Binding var composerHeight: CGFloat
    @Binding var composerFocused: Bool
    let close: () -> Void
    let cycle: (Bool) -> Void
    let chooseAttachments: () -> Void

    private var isLocal: Bool { store.selectedProvider == .apple || store.selectedProvider == .ollama }

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                if !store.draftAttachments.isEmpty {
                    AIChatAttachmentStrip(attachments: store.draftAttachments, remove: store.removeAttachment)
                        .padding(.horizontal, 10).padding(.top, 8)
                }
                composerInput
                composerActions
            }
            .background {
                RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .textBackgroundColor))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(composerFocused ? NotchPalette.accent.opacity(0.7) : NotchPalette.separator)
            }
            privacyFooter
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 12)
    }

    private var composerInput: some View {
        ZStack(alignment: .topLeading) {
            AIChatComposer(text: $store.draft, height: $composerHeight, focused: $composerFocused,
                           submit: store.send, close: close, cycle: cycle)
                .frame(height: composerHeight)
            if store.draft.isEmpty {
                Text("Напишите сообщение…")
                    .font(.system(size: 14)).foregroundStyle(NotchPalette.secondary)
                    .padding(.leading, 14).padding(.top, 12).allowsHitTesting(false)
            }
        }
    }

    private var composerActions: some View {
        HStack(spacing: 6) {
            Button(action: chooseAttachments) {
                Image(systemName: "paperclip").font(.system(size: 14)).frame(width: 32, height: 36)
            }
            .buttonStyle(AIChatQuietButtonStyle())
            .disabled(store.isStreaming || store.isImportingAttachments || store.draftAttachments.count >= 4)
            .help("Добавить файл или скриншот · можно перетащить в чат")
            .accessibilityLabel("Прикрепить файлы")
            if store.isImportingAttachments { ProgressView().controlSize(.mini) }
            Text("↵ отправить").foregroundStyle(NotchPalette.secondary)
            Text("·  ⇧↵ новая строка").foregroundStyle(NotchPalette.secondary)
            Spacer()
            if store.draft.count > 7_000 {
                Text("\(store.draft.count)/8000").monospacedDigit()
                    .foregroundStyle(store.draft.count > 8_000 ? Color(nsColor: .systemRed) : NotchPalette.secondary)
            }
            sendButton
        }
        .font(.system(size: 10))
        .padding(.leading, 14).padding(.trailing, 6).padding(.bottom, 4)
    }

    private var sendButton: some View {
        Button {
            if store.isStreaming { store.stop() } else { store.send() }
        } label: {
            Image(systemName: store.isStreaming ? "stop.fill" : "arrow.up")
                .font(.system(size: store.isStreaming ? 12 : 16, weight: .semibold))
                .foregroundStyle(store.isStreaming || store.canSend ? Color(nsColor: .alternateSelectedControlTextColor) : NotchPalette.secondary)
                .frame(width: 32, height: 32)
                .background {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(store.isStreaming || store.canSend ? NotchPalette.accent : NotchPalette.raised)
                }
                .frame(width: 40, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!store.isStreaming && !store.canSend)
        .help(store.isStreaming ? "Остановить ответ" : "Отправить сообщение")
        .accessibilityLabel(store.isStreaming ? "Остановить ответ" : "Отправить сообщение")
    }

    private var privacyFooter: some View {
        HStack(spacing: 5) {
            Image(systemName: isLocal ? "lock" : "cloud")
            Text(isLocal ? "Локально на Mac" : "\(store.selectedProvider.chatTitle) · облако")
            Spacer()
            Text("История на этом Mac")
                .help("Диалоги сохраняются локально. Найти, закрепить или удалить чат можно в истории.")
        }
        .font(.system(size: 10)).foregroundStyle(NotchPalette.secondary)
        .padding(.horizontal, 4)
    }
}

private struct AIChatComposer: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    @Binding var focused: Bool
    let submit: () -> Void
    let close: () -> Void
    let cycle: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 52))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        let editor = ChatTextView(frame: scroll.bounds)
        editor.isRichText = false
        editor.drawsBackground = false
        editor.textColor = .labelColor
        editor.insertionPointColor = .controlAccentColor
        editor.font = .systemFont(ofSize: 14)
        editor.textContainerInset = NSSize(width: 14, height: 12)
        editor.textContainer?.lineFragmentPadding = 0
        editor.minSize = NSSize(width: 0, height: 52)
        editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.allowsUndo = true
        editor.identifier = NSUserInterfaceItemIdentifier("nool.launcher.chat-composer")
        editor.setAccessibilityLabel("Сообщение AI")
        editor.delegate = context.coordinator
        editor.onFocusChange = { [weak coordinator = context.coordinator] focused in
            Task { @MainActor in coordinator?.parent.focused = focused }
        }
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? NSTextView else { return }
        if editor.string != text { editor.string = text }
        editor.textColor = .labelColor
        editor.insertionPointColor = .controlAccentColor
        context.coordinator.measure(editor)
    }

    private final class ChatTextView: NSTextView {
        var onFocusChange: ((Bool) -> Void)?
        override func becomeFirstResponder() -> Bool {
            let result = super.becomeFirstResponder()
            if result { onFocusChange?(true) }
            return result
        }
        override func resignFirstResponder() -> Bool {
            let result = super.resignFirstResponder()
            if result { onFocusChange?(false) }
            return result
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: AIChatComposer
        init(_ parent: AIChatComposer) { self.parent = parent }

        func measure(_ editor: NSTextView) {
            guard let layout = editor.layoutManager, let container = editor.textContainer else { return }
            layout.ensureLayout(for: container)
            let desired = min(112, max(52, ceil(layout.usedRect(for: container).height + 24)))
            guard abs(parent.height - desired) > 0.5 else { return }
            Task { @MainActor [weak self] in self?.parent.height = desired }
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.text = view.string
            measure(view)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch NSStringFromSelector(selector) {
            case "insertNewline:":
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
                parent.submit()
            case "cancelOperation:": parent.close()
            case "insertTab:": parent.cycle(false)
            case "insertBacktab:": parent.cycle(true)
            default: return false
            }
            return true
        }
    }
}
