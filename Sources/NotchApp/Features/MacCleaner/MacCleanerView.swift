import SwiftUI

struct MacCleanerView: View {
    @ObservedObject var store: MacCleanerStore
    @State private var isCleanButtonHovered = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var detailBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.082, green: 0.090, blue: 0.110)
            : Color(nsColor: .windowBackgroundColor)
    }

    private var showsProgressOverlay: Bool {
        store.isCleaning || store.isPostCleanRescanning
    }

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                MacCleanerSidebar(store: store, onSelect: selectSection)

                Rectangle()
                    .fill(NotchPalette.separator)
                    .frame(width: 1)

                VStack(spacing: 0) {
                    header

                    Rectangle()
                        .fill(NotchPalette.separator)
                        .frame(height: 1)

                    ScrollView {
                        sectionContent
                            .padding(.horizontal, 26)
                            .padding(.top, 20)
                            .padding(.bottom, 24)
                            .frame(maxWidth: store.selectedSection == .uninstaller ? 1040 : 760, alignment: .leading)
                            .frame(maxWidth: .infinity, alignment: .top)
                    }
                    .scrollIndicators(.automatic)

                    if store.lastScanDate != nil || !store.selectedItems.isEmpty || store.isCleaning {
                        Rectangle()
                            .fill(NotchPalette.separator)
                            .frame(height: 1)
                        bottomActionBar
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(detailBackground)
            }
            .allowsHitTesting(!showsProgressOverlay && store.pendingConfirmation == nil)

            if showsProgressOverlay {
                MacCleanerProgressOverlay(store: store)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    .zIndex(20)
            } else if let request = store.pendingConfirmation {
                MacCleanerConfirmOverlay(
                    request: request,
                    preferences: store.preferences,
                    onDismiss: dismissConfirmation
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(15)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.88), value: showsProgressOverlay)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.88), value: store.pendingConfirmation?.id)
        .frame(minWidth: 800, idealWidth: 920, minHeight: 560, idealHeight: 640)
        .foregroundStyle(NotchPalette.text)
        .tint(NotchPalette.accent)
        .onAppear {
            store.refreshEnvironmentStatus()
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: store.selectedSection.iconName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 34, height: 34)
                .background(
                    NotchPalette.accentSurface,
                    in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(NotchPalette.accentBorder, lineWidth: 0.75)
                }

            VStack(alignment: .leading, spacing: 2) {
                Text(store.selectedSection.title)
                    .font(.system(size: 19, weight: .semibold))
                    .tracking(-0.2)
                Text(store.selectedSection.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(NotchPalette.secondary)
            }

            Spacer(minLength: 10)

            if store.isScanning && !store.isPostCleanRescanning {
                Button("Остановить", action: store.cancelScan)
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
            } else {
                Button { store.startFullScan() } label: {
                    Label(store.lastScanDate == nil ? "Сканировать" : "Пересканировать", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(store.isCleaning || store.isPostCleanRescanning)
            }
        }
        .padding(.horizontal, 26)
        .padding(.top, 24)
        .padding(.bottom, 16)
    }

    @ViewBuilder
    private var sectionContent: some View {
        switch store.selectedSection {
        case .overview:
            MacCleanerOverviewView(store: store, onOpenSection: selectSection)
        case .systemJunk, .developerJunk, .messengersAndBrowsers:
            MacCleanerCategoryListView(store: store, section: store.selectedSection)
        case .largeFiles:
            MacCleanerLargeFilesView(store: store)
        case .uninstaller:
            MacCleanerUninstallerView(store: store)
        }
    }

    private var bottomActionBar: some View {
        let isDisabled = store.selectedItems.isEmpty || store.isScanning || store.isCleaning
        let isPermanent = store.preferences.deletionMode == .permanent
        let buttonTint = isPermanent ? Color.signalCoral : NotchPalette.accent

        return HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("К очистке: \(MacCleanerByteFormatter.string(store.selectedTotalBytes))")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("\(store.selectedItems.count) объектов · \(store.preferences.deletionMode.title.lowercased())")
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .foregroundStyle(NotchPalette.secondary)
            }

            Spacer()

            Picker("Способ удаления", selection: Binding(
                get: { store.preferences.deletionMode },
                set: { store.preferences.deletionMode = $0 }
            )) {
                ForEach(MacCleanerDeletionMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 224)

            Button(action: presentCleanConfirmation) {
                HStack(spacing: 7) {
                    Image(systemName: isPermanent ? "trash.fill" : "bubbles.and.sparkles")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(store.selectedItems.isEmpty
                        ? "Очистить"
                        : "Очистить · \(MacCleanerByteFormatter.string(store.selectedTotalBytes))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(isPermanent ? Color.white : Color.black.opacity(0.88))
                .padding(.horizontal, 18)
                .frame(height: 36)
                .background(
                    buttonTint.opacity(isDisabled ? 0.32 : (isCleanButtonHovered ? 0.90 : 1.0)),
                    in: Capsule()
                )
                .shadow(
                    color: isDisabled ? .clear : buttonTint.opacity(isCleanButtonHovered ? 0.44 : 0.24),
                    radius: isCleanButtonHovered ? 12 : 8,
                    y: 3
                )
            }
            .buttonStyle(NotchButtonStyle())
            .onHover { isCleanButtonHovered = $0 }
            .disabled(isDisabled)
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .background(NotchPalette.raised.opacity(0.5))
    }

    private func presentCleanConfirmation() {
        let selected = store.selectedItems
        guard !selected.isEmpty else { return }

        let sections: [MacCleanerSection] = [
            .systemJunk, .developerJunk, .messengersAndBrowsers, .largeFiles, .uninstaller,
        ]
        let breakdown: [MacCleanerConfirmBreakdownRow] = sections.compactMap { section in
            let sectionSelected = selected.filter { $0.category.section == section }
            guard !sectionSelected.isEmpty else { return nil }
            let bytes = sectionSelected.reduce(0) { $0 &+ $1.sizeBytes }
            return MacCleanerConfirmBreakdownRow(
                id: section.id,
                iconName: section.iconName,
                title: section.title,
                countLabel: "\(sectionSelected.count) шт.",
                sizeBytes: bytes
            )
        }

        let hasDirectPermanentTargets = selected.contains {
            $0.category == .trash || ($0.safety == .safe && $0.olderThanDate != nil)
        }
        let extraNote: String? = hasDirectPermanentTargets
            ? "Корзина и внутренние кэши мессенджеров с отбором по возрасту удаляются сразу напрямую, чтобы не переполнять Корзину."
            : nil

        store.pendingConfirmation = MacCleanerConfirmRequest(
            title: "Очистить выбранные объекты?",
            subtitle: "После очистки NooL автоматически пересканирует диск, чтобы показать актуальное свободное место.",
            iconName: "bubbles.and.sparkles",
            confirmButtonTitle: "Очистить \(MacCleanerByteFormatter.string(store.selectedTotalBytes))",
            isDestructiveStyle: false,
            totalBytes: store.selectedTotalBytes,
            itemCount: selected.count,
            breakdown: breakdown,
            extraNote: extraNote,
            onConfirm: { store.cleanSelectedItems() }
        )
    }

    private func dismissConfirmation() {
        store.pendingConfirmation = nil
    }

    private func selectSection(_ section: MacCleanerSection) {
        guard section != store.selectedSection else { return }
        if reduceMotion {
            store.selectedSection = section
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                store.selectedSection = section
            }
        }
    }
}
