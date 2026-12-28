import SwiftUI

struct MacCleanerConfirmBreakdownRow: Identifiable, Sendable {
    let id: String
    let iconName: String
    let title: String
    let countLabel: String
    let sizeBytes: UInt64
}

struct MacCleanerConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    let iconName: String
    let confirmButtonTitle: String
    let isDestructiveStyle: Bool
    let totalBytes: UInt64
    let itemCount: Int
    let breakdown: [MacCleanerConfirmBreakdownRow]
    let extraNote: String?
    let onConfirm: @MainActor () -> Void

    init(
        title: String,
        subtitle: String,
        iconName: String,
        confirmButtonTitle: String,
        isDestructiveStyle: Bool,
        totalBytes: UInt64,
        itemCount: Int,
        breakdown: [MacCleanerConfirmBreakdownRow],
        extraNote: String? = nil,
        onConfirm: @escaping @MainActor () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.confirmButtonTitle = confirmButtonTitle
        self.isDestructiveStyle = isDestructiveStyle
        self.totalBytes = totalBytes
        self.itemCount = itemCount
        self.breakdown = breakdown
        self.extraNote = extraNote
        self.onConfirm = onConfirm
    }
}

/// Custom Obsidian/NotchPalette modal confirmation card replacing native macOS sheets.
struct MacCleanerConfirmOverlay: View {
    let request: MacCleanerConfirmRequest
    @ObservedObject var preferences: MacCleanerPreferences
    let onDismiss: () -> Void

    @State private var isConfirmHovered = false
    @Environment(\.colorScheme) private var colorScheme

    private var isPermanent: Bool {
        preferences.deletionMode == .permanent
    }

    private var accentColor: Color {
        (request.isDestructiveStyle || isPermanent) ? Color.signalCoral : NotchPalette.accent
    }

    private var modalBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.095, green: 0.105, blue: 0.130)
            : Color(nsColor: .windowBackgroundColor)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(colorScheme == .dark ? 0.56 : 0.34)
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            VStack(spacing: 16) {
                headerSection

                if !request.breakdown.isEmpty {
                    breakdownCard
                }

                deletionModeCard
                buttonsRow
            }
            .padding(22)
            .frame(width: 440)
            .background(modalBackground, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(accentColor.opacity(0.32), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.42), radius: 28, y: 14)
        }
    }

    private var headerSection: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.14))
                    .frame(width: 56, height: 56)
                Circle()
                    .strokeBorder(accentColor.opacity(0.38), lineWidth: 1)
                    .frame(width: 56, height: 56)
                Image(systemName: request.iconName)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(accentColor)
            }

            VStack(spacing: 4) {
                Text(request.title)
                    .font(.system(size: 17, weight: .bold))
                    .multilineTextAlignment(.center)
                Text(request.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(NotchPalette.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                Text(MacCleanerByteFormatter.string(request.totalBytes))
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
                Text("· \(request.itemCount) шт.")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(accentColor.opacity(0.10), in: Capsule())
        }
    }

    private var breakdownCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(request.breakdown.prefix(5).enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider().padding(.horizontal, 12) }
                HStack(spacing: 9) {
                    Image(systemName: row.iconName)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(NotchPalette.accent)
                        .frame(width: 20)
                    Text(row.title)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(row.countLabel)
                        .font(.system(size: 10.5))
                        .foregroundStyle(NotchPalette.secondary)
                    Text(MacCleanerByteFormatter.string(row.sizeBytes))
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var deletionModeCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Picker("Способ удаления", selection: $preferences.deletionMode) {
                ForEach(MacCleanerDeletionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 6) {
                Image(systemName: isPermanent ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(isPermanent ? Color.signalCoral : Color.signalMint)
                Text(preferences.deletionMode.description)
                    .font(.system(size: 10.5))
                    .foregroundStyle(NotchPalette.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !isPermanent, let extraNote = request.extraNote {
                Text(extraNote)
                    .font(.system(size: 10))
                    .foregroundStyle(NotchPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isPermanent ? Color.signalCoral.opacity(0.35) : NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private var buttonsRow: some View {
        HStack(spacing: 10) {
            Button(action: onDismiss) {
                Text("Отмена")
                    .font(.system(size: 12.5, weight: .medium))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                    }
            }
            .buttonStyle(NotchButtonStyle())
            .keyboardShortcut(.cancelAction)

            Button {
                let action = request.onConfirm
                onDismiss()
                action()
            } label: {
                Label(request.confirmButtonTitle, systemImage: isPermanent ? "trash.fill" : "sparkles")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isPermanent || request.isDestructiveStyle ? Color.white : Color.black.opacity(0.88))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(
                        accentColor.opacity(isConfirmHovered ? 0.90 : 1.0),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .shadow(color: accentColor.opacity(isConfirmHovered ? 0.42 : 0.24), radius: 10, y: 4)
            }
            .buttonStyle(NotchButtonStyle())
            .onHover { isConfirmHovered = $0 }
            .keyboardShortcut(.defaultAction)
        }
    }
}
