import SwiftUI

struct LauncherLanguageCard: View {
    let card: LauncherLanguageCardData
    let selected: Bool
    @State private var hovered = false

    private var iconName: String {
        card.kind == .translation ? "globe" : "book.closed.fill"
    }

    private var headerTitle: String {
        card.kind == .translation ? "ПЕРЕВОД · \(card.badge)" : card.badge
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 2)
                .fill(selected ? ObsidianTheme.mint : ObsidianTheme.mint.opacity(0.42))
                .frame(width: 3)
                .padding(.vertical, 2)
                .shadow(color: selected ? ObsidianTheme.mint.opacity(0.7) : .clear, radius: 4)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Label(headerTitle, systemImage: iconName)
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.1)
                        .foregroundStyle(ObsidianTheme.mint.opacity(0.9))

                    if let phonetic = card.phonetic, !phonetic.isEmpty {
                        Text(phonetic)
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .foregroundStyle(ObsidianTheme.textSecondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text(card.sourceLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(ObsidianTheme.textMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.white.opacity(0.05), in: Capsule())

                    if selected {
                        ObsidianKeycap(text: "↵", accented: true)
                    }
                }

                Text(card.primaryText)
                    .font(.system(size: card.kind == .translation ? 17 : 13.5, weight: .semibold))
                    .foregroundStyle(ObsidianTheme.textPrimary)
                    .lineLimit(card.kind == .translation ? 3 : 4)
                    .fixedSize(horizontal: false, vertical: true)

                if !card.details.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(card.details, id: \.self) { line in
                            Text(line)
                                .font(.system(size: 11.5))
                                .foregroundStyle(ObsidianTheme.textSecondary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 2)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    selected
                        ? ObsidianTheme.mint.opacity(0.11)
                        : (hovered ? Color.white.opacity(0.06) : ObsidianTheme.mint.opacity(0.055))
                )
        )
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    selected ? ObsidianTheme.mintBorder : ObsidianTheme.mint.opacity(0.18),
                    lineWidth: 0.9
                )
        }
        .onHover { hovered = $0 }
    }
}
