import AppKit
import SwiftUI

struct NotchSettingsSidebar: View {
    let visibleSections: [NotchSettingsSection]
    let selectedSection: NotchSettingsSection
    let onSelect: (NotchSettingsSection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.topthird.inset.filled")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(NotchPalette.accent, in: RoundedRectangle(cornerRadius: 10))

                VStack(alignment: .leading, spacing: 1) {
                    Text("NooL App")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Настройки")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                }
            }
            .padding(.bottom, 14)

            ScrollView {
                VStack(spacing: 6) {
                    ForEach(visibleSections) { section in
                        sidebarButton(section)
                    }
                }
            }
            .scrollIndicators(.hidden)

            Spacer()

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Label("Выйти из NooL App", systemImage: "power")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.signalCoral)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .padding(.horizontal, 11)
            }
            .buttonStyle(NotchButtonStyle())
        }
        .padding(16)
        .frame(width: 172)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(.thinMaterial)
    }

    private func sidebarButton(_ section: NotchSettingsSection) -> some View {
        let isSelected = selectedSection == section
        return Button {
            onSelect(section)
        } label: {
            Label(section.title, systemImage: section.iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(isSelected ? NotchPalette.text : NotchPalette.secondary)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .padding(.horizontal, 11)
                .background(
                    isSelected ? NotchPalette.accent.opacity(0.12) : .clear,
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
        }
        .buttonStyle(NotchButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
