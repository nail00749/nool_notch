import SwiftUI

struct MacCleanerDiskOverviewCard: View {
    let disk: MacCleanerDiskOverview?
    let selectedBytes: UInt64
    let cardBackground: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Label("Хранилище Mac", systemImage: "internaldrive.fill")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if let disk {
                    Text("Свободно \(MacCleanerByteFormatter.string(disk.availableBytes)) из \(MacCleanerByteFormatter.string(disk.totalBytes))")
                        .font(.system(size: 11.5, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(NotchPalette.secondary)
                }
            }

            if let disk, disk.totalBytes > 0 {
                let reclaimableFraction = min(
                    Double(selectedBytes) / Double(disk.totalBytes),
                    disk.usedFraction
                )
                let retainedUsedFraction = max(0, disk.usedFraction - reclaimableFraction)

                GeometryReader { proxy in
                    HStack(spacing: 1) {
                        if retainedUsedFraction > 0 {
                            Rectangle()
                                .fill(disk.usedFraction >= 0.88 ? Color.signalCoral : Color.secondary.opacity(0.55))
                                .frame(width: max(2, proxy.size.width * retainedUsedFraction))
                        }
                        if reclaimableFraction > 0 {
                            Rectangle()
                                .fill(NotchPalette.accent)
                                .frame(width: max(4, proxy.size.width * reclaimableFraction))
                        }
                        Spacer(minLength: 0)
                    }
                    .background(NotchPalette.track)
                    .clipShape(Capsule())
                }
                .frame(height: 10)

                HStack(spacing: 16) {
                    legendDot(color: disk.usedFraction >= 0.88 ? .signalCoral : .secondary.opacity(0.7),
                              label: "Занято: \(MacCleanerByteFormatter.string(disk.usedBytes))")
                    if selectedBytes > 0 {
                        legendDot(color: NotchPalette.accent,
                                  label: "К очистке: \(MacCleanerByteFormatter.string(selectedBytes))")
                    }
                    if disk.purgeableBytes > 10_000_000 {
                        legendDot(color: .signalCyan,
                                  label: "Очищаемо macOS: \(MacCleanerByteFormatter.string(disk.purgeableBytes))")
                    }
                }
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(NotchPalette.secondary)
            }
        }
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
    }
}
