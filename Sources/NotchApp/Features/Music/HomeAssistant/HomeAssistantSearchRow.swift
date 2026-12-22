import SwiftUI

struct HomeAssistantSearchResultRow: View {
    let item: MusicAssistantSearchResult
    let isBusy: Bool
    var compact: Bool = false
    let onPlay: () -> Void
    let onPlayNext: () -> Void
    var onStartRadio: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: compact ? 7 : 9) {
            Button(action: onPlay) {
                HStack(spacing: compact ? 7 : 9) {
                    thumbnail
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.name)
                            .font(.system(size: compact ? 11 : 11.5, weight: .semibold))
                            .foregroundStyle(NotchPalette.text)
                            .lineLimit(1)
                        HStack(spacing: 4) {
                            if !item.artist.isEmpty {
                                Text(item.artist)
                                    .lineLimit(1)
                            }
                            if let provider = item.providerDisplayName {
                                Text(provider)
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(providerColor(provider).opacity(0.22), in: Capsule())
                                    .foregroundStyle(providerColor(provider))
                            } else {
                                Text("· \(item.mediaTypeDisplayName)")
                            }
                        }
                        .font(.system(size: compact ? 9 : 9.5))
                        .foregroundStyle(NotchPalette.secondary)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isBusy)

            HStack(spacing: 4) {
                if let onStartRadio, item.mediaType == "track" || item.mediaType == "artist" {
                    actionIconButton(
                        systemName: "dot.radiowaves.left.and.right",
                        help: "Включить волну / радио",
                        action: onStartRadio
                    )
                }
                actionIconButton(
                    systemName: "text.insert",
                    help: "Добавить следующим в очередь",
                    action: onPlayNext
                )
            }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 4 : 5)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }

    private var thumbnail: some View {
        let size: CGFloat = compact ? 28 : 34
        return Group {
            if let url = item.resolvedImageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        placeholderIcon
                    }
                }
            } else {
                placeholderIcon
            }
        }
        .frame(width: size, height: size)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: compact ? 6 : 7))
    }

    private var placeholderIcon: some View {
        Image(systemName: icon(for: item.mediaType))
            .font(.system(size: compact ? 11 : 13, weight: .medium))
            .foregroundStyle(NotchPalette.accent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actionIconButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        let size: CGFloat = compact ? 22 : 26
        return Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: compact ? 9.5 : 10.5, weight: .semibold))
                .foregroundStyle(NotchPalette.secondary)
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.07), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .help(help)
    }

    private func icon(for mediaType: String) -> String {
        switch mediaType.lowercased() {
        case "album": "square.stack.fill"
        case "playlist": "music.note.list"
        case "artist": "person.fill"
        default: "music.note"
        }
    }

    private func providerColor(_ provider: String) -> Color {
        switch provider {
        case "Яндекс": Color(red: 1.0, green: 0.80, blue: 0.25)
        case "YT Music": Color(red: 1.0, green: 0.35, blue: 0.35)
        default: NotchPalette.accent
        }
    }
}
