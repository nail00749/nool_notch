import AppKit
import SwiftUI

struct LauncherResultRow: View {
    let result: LauncherResult
    let selected: Bool
    let icons: LauncherIcons
    let clipboardData: Data?
    @State private var icon: NSImage?
    @State private var hovered = false

    var body: some View {
        if case .calculation(let value) = result.payload {
            calculationCard(value: value)
        } else if case .language(let card) = result.payload {
            LauncherLanguageCard(card: card, selected: selected)
        } else {
            standardRow
        }
    }

    private func calculationCard(value: String) -> some View {
        HStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 2)
                .fill(selected ? ObsidianTheme.mint : ObsidianTheme.mint.opacity(0.4))
                .frame(width: 3, height: 42)
                .shadow(color: selected ? ObsidianTheme.mint.opacity(0.7) : .clear, radius: 4)
            VStack(alignment: .leading, spacing: 4) {
                Label("КАЛЬКУЛЯТОР", systemImage: "equal.square.fill")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(ObsidianTheme.mint.opacity(0.85))
                Text(result.subtitle)
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(ObsidianTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ObsidianTheme.mint)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if selected {
                ObsidianKeycap(text: "↵", accented: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(ObsidianTheme.mint.opacity(selected ? 0.12 : 0.07))
        )
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    selected ? ObsidianTheme.mintBorder : ObsidianTheme.mint.opacity(0.20),
                    lineWidth: 1
                )
        }
        .onHover { hovered = $0 }
    }

    private var standardRow: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(selected ? ObsidianTheme.mint : .clear)
                .frame(width: 3, height: 24)
                .shadow(color: selected ? ObsidianTheme.mint.opacity(0.75) : .clear, radius: 4)
            Group {
                if let icon {
                    Image(nsImage: icon).resizable().scaledToFit().padding(3)
                } else {
                    Image(systemName: symbol).font(.system(size: 19, weight: .regular))
                        .foregroundStyle(selected ? ObsidianTheme.mint : ObsidianTheme.textSecondary)
                }
            }
            .frame(width: 36, height: 36)
            .background(ObsidianTheme.obsidianElevated, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(result.title)
                    .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                    .lineLimit(1)
                Text(result.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(selected ? ObsidianTheme.textPrimary.opacity(0.68) : ObsidianTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            Text(kind)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(selected ? ObsidianTheme.mint.opacity(0.9) : ObsidianTheme.textMuted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    selected ? ObsidianTheme.mint.opacity(0.12) : Color.white.opacity(0.05),
                    in: Capsule()
                )
            if selected {
                ObsidianKeycap(text: "↵", accented: true)
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(selected ? LauncherSelectionStyle.background : (hovered ? Color.white.opacity(0.045) : .clear))
        )
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(ObsidianTheme.mint.opacity(0.28), lineWidth: 0.8)
            }
        }
        .onHover { hovered = $0 }
        .task(id: result.id) { icon = await icons.image(for: result, clipboardData: clipboardData) }
    }

    private var symbol: String {
        switch result.payload {
        case .application: "app.dashed"
        case .file: "doc"
        case .clipboard: "clipboard"
        case .snippet: "bookmark"
        case .calculation: "equal.square"
        case .language(let card): card.kind == .translation ? "globe" : "book.closed"
        case .nool(_, let kind): kind.symbol
        case .windowAction(let action): action.systemImage
        case .windowLayout, .windowLayoutManager: "rectangle.split.2x1"
        case .workspace, .workspaceManager: "square.grid.2x2"
        case .speedTest: "speedometer"
        case .networkDiagnostics: "network"
        case .screenTextCapture: "text.viewfinder"
        case .mirror: "web.camera"
        case .cleaningMode: "lock.fill"
        case .macCleaner: "bubbles.and.sparkles"
        case .macCleanerUninstaller: "square.stack.3d.up"
        case .displayMode, .displayMain: "display.2"
        }
    }

    private var kind: String {
        switch result.payload {
        case .application: "Приложение"
        case .file: "Файл"
        case .clipboard: "Буфер"
        case .snippet: "Шаблон"
        case .calculation: "Калькулятор"
        case .language(let card): card.kind == .translation ? "Перевод" : "Словарь"
        case .nool(_, let kind): kind.title
        case .windowAction, .windowLayoutManager: "Окна"
        case .windowLayout: "Раскладка"
        case .workspace: "Пространство"
        case .workspaceManager: "Настройка"
        case .speedTest: "Сеть"
        case .networkDiagnostics: "Сеть"
        case .screenTextCapture: "Текст"
        case .mirror: "Камера"
        case .cleaningMode: "Чистка"
        case .macCleaner: "Очистка"
        case .macCleanerUninstaller: "Приложения"
        case .displayMode, .displayMain: "Дисплей"
        }
    }
}

enum LauncherSelectionStyle {
    static let background = Color.white.opacity(0.085)
    static let text = ObsidianTheme.textPrimary
}
