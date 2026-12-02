import AppKit
import SwiftUI

struct AIChatAttachmentStrip: View {
    let attachments: [AIChatAttachment]
    let remove: ((UUID) -> Void)?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(attachments) { attachment in
                    HStack(spacing: 8) {
                        if let data = attachment.imageData, let image = NSImage(data: data) {
                            Image(nsImage: image).resizable().scaledToFill()
                                .frame(width: 38, height: 38).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            Image(systemName: "doc.text").font(.system(size: 18)).foregroundStyle(NotchPalette.accent)
                                .frame(width: 30, height: 38)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(attachment.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                            Text(attachment.kind == .image ? "Изображение" : "\(attachment.text.count) символов")
                                .font(.system(size: 10)).foregroundStyle(NotchPalette.secondary)
                        }.frame(maxWidth: 135, alignment: .leading)
                        if let remove {
                            Button { remove(attachment.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 10)).frame(width: 28, height: 32)
                            }.buttonStyle(.plain).help("Удалить вложение")
                                .accessibilityLabel("Удалить \(attachment.name)")
                        }
                    }
                    .padding(6)
                    .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8))
                    .help(attachment.name)
                }
            }
        }.frame(height: 50)
    }
}

struct AIChatProviderIcon: View {
    let provider: AIChatProviderID
    let size: CGFloat

    var body: some View {
        Group {
            switch provider {
            case .apple:
                Image(systemName: appleSymbol).font(.system(size: size, weight: .medium))
                    .foregroundStyle(NotchPalette.accent)
            case .codex:
                Image("QuotaChatGPT", bundle: .module).resizable().renderingMode(.template).scaledToFit()
                    .foregroundStyle(NotchPalette.text.opacity(0.85))
            case .claude:
                Image("QuotaClaude", bundle: .module).resizable().renderingMode(.template).scaledToFit()
                    .foregroundStyle(NotchPalette.secondary)
            case .ollama:
                Image("QuotaOllama", bundle: .module).resizable().renderingMode(.template).scaledToFit()
                    .foregroundStyle(NotchPalette.text.opacity(0.85))
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }

    private var appleSymbol: String {
        if #available(macOS 15.0, *) { "apple.intelligence" } else { "sparkles" }
    }
}

extension AIChatProviderID {
    var chatTitle: String {
        switch self {
        case .apple: "Apple Intelligence"
        case .codex: "Codex"
        case .claude: "Claude"
        case .ollama: "Ollama"
        }
    }
}

struct AIChatQuietButtonStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovered ? NotchPalette.text : NotchPalette.secondary)
            .background(
                NotchPalette.raised.opacity(configuration.isPressed ? 1 : (hovered ? 0.75 : 0)),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .onHover { hovered = $0 }
    }
}

struct AIChatSuggestionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(enabled ? NotchPalette.text : NotchPalette.secondary)
            .padding(.horizontal, 13).frame(height: 40)
            .background(NotchPalette.raised.opacity(configuration.isPressed ? 1 : (hovered ? 0.85 : 0.6)),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(NotchPalette.separator))
            .onHover { hovered = $0 }
    }
}
