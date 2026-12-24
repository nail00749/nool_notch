import SwiftUI

/// Folder-like smart home cell in NooL Dock: shows a 2x2 live mini-grid of top
/// devices and opens a spacious 2-column tile folder popover on click.
struct DockHomeAssistantWidget: View {
    @ObservedObject var store: HomeAssistantStore
    let span: Int
    let interactionChanged: (Bool) -> Void
    let arrowEdge: Edge
    let dismissalEpoch: Int
    let onOpenNotchPanel: () -> Void

    @State private var showsFolder = false

    private var previewEntities: [HomeAssistantEntity] {
        let favorites = store.favoriteEntities
        let source = favorites.isEmpty
            ? (store.primaryHomeEntities.isEmpty ? store.entities : store.primaryHomeEntities)
            : favorites
        return Array(source.prefix(4))
    }

    var body: some View {
        HStack(spacing: 9) {
            folderIcon
                .frame(width: 44, height: 44)
            if span > 1 {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Умный дом")
                        .font(.system(size: 11, weight: .semibold))
                    Text(store.dockSummaryText)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.56))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, span > 1 ? 8 : 0)
        .dockWidgetSurface()
        .dockTapTarget("Умный дом") { showsFolder.toggle() }
        .help("Папка «Умный дом» (Home Assistant)\nЩелчок: открыть плитки устройств")
        .onChange(of: dismissalEpoch) { _, _ in
            showsFolder = false
        }
        .dockPopover(isPresented: $showsFolder, arrowEdge: arrowEdge) {
            DockHomeAssistantFolderSurface(
                store: store,
                onOpenNotchPanel: {
                    showsFolder = false
                    onOpenNotchPanel()
                }
            )
            .onAppear { interactionChanged(true) }
            .onDisappear { interactionChanged(false) }
        }
    }

    private var folderIcon: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if !store.isConfigured || previewEntities.isEmpty {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(.white.opacity(0.08))
                        Image(systemName: "house.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(store.activeLightsCount > 0 ? Color.signalAmber : .white.opacity(0.85))
                    }
                } else {
                    let slots = previewEntities
                    Grid(horizontalSpacing: 3.5, verticalSpacing: 3.5) {
                        GridRow {
                            miniSlot(slots.indices.contains(0) ? slots[0] : nil)
                            miniSlot(slots.indices.contains(1) ? slots[1] : nil)
                        }
                        GridRow {
                            miniSlot(slots.indices.contains(2) ? slots[2] : nil)
                            miniSlot(slots.indices.contains(3) ? slots[3] : nil)
                        }
                    }
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(.white.opacity(0.08))
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(.white.opacity(0.14), lineWidth: 0.75)
                    }
                }
            }
            .accessibilityHidden(true)

            if store.activeControllableCount > 0 {
                Text("\(min(store.activeControllableCount, 99))")
                    .font(.system(size: 8.5, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.black.opacity(0.88))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.signalAmber, in: Capsule())
                    .offset(x: 3, y: -3)
            }
        }
    }

    private func miniSlot(_ entity: HomeAssistantEntity?) -> some View {
        let tint: Color = {
            guard let entity else { return .white.opacity(0.07) }
            if entity.isActive {
                return entity.domain == .light ? Color.signalAmber : Color.signalMint
            }
            return .white.opacity(0.13)
        }()

        return ZStack {
            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                .fill(tint)
            if let entity {
                Image(systemName: entity.symbolName)
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(entity.isActive ? .black.opacity(0.85) : .white.opacity(0.82))
            }
        }
        .frame(width: 16, height: 16)
    }
}

private struct DockHomeAssistantFolderSurface: View {
    @ObservedObject var store: HomeAssistantStore
    let onOpenNotchPanel: () -> Void

    @State private var selectedFilter: HomeAssistantPanelFilter = .home
    @State private var didPickInitial = false

    private var displayedEntities: [HomeAssistantEntity] {
        selectedFilter.entities(in: store)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            folderHeader

            if !store.isConfigured {
                unconfiguredState
            } else {
                HomeAssistantFilterStrip(store: store, selectedFilter: $selectedFilter, showCounts: false)
                tileGrid
            }
        }
        .padding(16)
        .frame(width: 396)
        .preferredColorScheme(.dark)
        .onAppear {
            store.reloadSharedCredentials()
            pickInitialFilterIfNeeded()
        }
        .onChange(of: store.entities.count) { _, _ in
            pickInitialFilterIfNeeded()
        }
    }

    private func pickInitialFilterIfNeeded() {
        guard !didPickInitial,
              let preferred = HomeAssistantPanelFilter.preferredInitialFilter(in: store) else {
            return
        }
        didPickInitial = true
        selectedFilter = preferred
    }

    private var folderHeader: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Умный дом")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                Text(store.dockSummaryText)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.56))
            }

            Spacer()

            Button {
                Task { await store.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 26, height: 26)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(store.isBusy)
            .help("Обновить состояния")

            Button(action: onOpenNotchPanel) {
                HStack(spacing: 4) {
                    Text("Чёлка")
                        .font(.system(size: 11, weight: .medium))
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(NotchPalette.accent)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(NotchPalette.accentSurface, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help("Открыть вкладку «Дом» в чёлке")
        }
    }

    @ViewBuilder
    private var tileGrid: some View {
        if displayedEntities.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: selectedFilter == .favorites ? "star" : "house")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.white.opacity(0.5))
                Text(selectedFilter == .favorites ? "Нет избранных устройств" : store.connectionStatus.displayText)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                if selectedFilter == .favorites {
                    Text("Нажмите на звёздочку на любой плитке в категориях, чтобы закрепить её здесь.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
        } else {
            HomeAssistantTileGrid(store: store, entities: displayedEntities, compact: true)
                .frame(maxHeight: 330)
        }
    }

    private var unconfiguredState: some View {
        VStack(spacing: 6) {
            Text("Home Assistant не подключён")
                .font(.system(size: 12, weight: .semibold))
            Text("Настройте подключение в Настройки → Умный дом.")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.58))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
    }
}
