import AppKit
import SwiftUI

struct MacCleanerAppListColumn: View {
    let apps: [MacCleanerAppInfo]
    let selectedAppID: String?
    @Binding var checkedAppIDs: Set<String>
    let checkedApps: [MacCleanerAppInfo]
    let checkedTotalBytes: UInt64
    let isCleaning: Bool
    let cardBackground: Color
    let onSelectApp: (MacCleanerAppInfo) -> Void
    let onRequestBatchDelete: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                    if index > 0 { Divider().padding(.leading, 40) }
                    appListRow(app)
                }
            }
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                    .allowsHitTesting(false)
            }

            if !checkedApps.isEmpty {
                batchActionCard
            }
        }
        .frame(width: 256)
    }

    private func appListRow(_ app: MacCleanerAppInfo) -> some View {
        let isSelected = selectedAppID == app.id
        let isChecked = checkedAppIDs.contains(app.id)
        return HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { isChecked },
                set: { checked in
                    if checked { checkedAppIDs.insert(app.id) }
                    else { checkedAppIDs.remove(app.id) }
                }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()

            Button { onSelectApp(app) } label: {
                HStack(spacing: 8) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
                        .resizable()
                        .scaledToFit()
                        .frame(width: 24, height: 24)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(app.name)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(NotchPalette.text)
                            .lineLimit(1)
                        Text(app.associatedFiles.isEmpty
                            ? MacCleanerByteFormatter.string(app.totalSizeBytes)
                            : "\(MacCleanerByteFormatter.string(app.totalSizeBytes)) · +\(app.associatedFiles.count) ост.")
                            .font(.system(size: 10))
                            .monospacedDigit()
                            .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isSelected ? NotchPalette.raisedHover : .clear)
    }

    private var batchActionCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Отмечено: \(checkedApps.count) прил.")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(MacCleanerByteFormatter.string(checkedTotalBytes))
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.accent)
            }
            HStack(spacing: 8) {
                Button("Снять") { checkedAppIDs.removeAll() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
                Button("Удалить все", action: onRequestBatchDelete)
                    .buttonStyle(.borderedProminent)
                    .tint(.signalCoral)
                    .controlSize(.small)
                    .disabled(isCleaning)
            }
        }
        .padding(11)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.signalCoral.opacity(0.35), lineWidth: 0.75)
        }
    }
}
