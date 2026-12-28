import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MacCleanerUninstallerView: View {
    private enum SubTab: String, CaseIterable, Identifiable {
        case apps
        case leftovers

        var id: String { rawValue }
        var title: String {
            switch self {
            case .apps: "Приложения"
            case .leftovers: "Хвосты удалённых"
            }
        }
    }

    @ObservedObject var store: MacCleanerStore
    @State private var activeTab: SubTab = .apps
    @State private var searchQuery = ""
    @State private var filter: MacCleanerAppFilter = .all
    @State private var sort: MacCleanerAppSort = .size
    @State private var selectedAppID: String?
    @State private var checkedAppIDs: Set<String> = []
    @State private var includeBundle = true
    @State private var selectedAssociatedIDs: Set<String> = []
    @State private var isDropTargeted = false
    @State private var dropNotice: String?
    @Environment(\.colorScheme) private var colorScheme

    private var filteredApps: [MacCleanerAppInfo] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let unusedCutoff = Date().addingTimeInterval(-90 * 86_400)
        let matching = store.apps.filter { app in
            let matchesQuery = query.isEmpty
                || app.name.localizedStandardContains(query)
                || (app.bundleIdentifier?.localizedStandardContains(query) ?? false)
            guard matchesQuery else { return false }
            switch filter {
            case .all: return true
            case .large: return app.totalSizeBytes >= 250_000_000
            case .unused: return app.lastUsedAt.map { $0 < unusedCutoff } ?? false
            case .withLeftovers: return !app.associatedFiles.isEmpty
            }
        }
        return matching.sorted { lhs, rhs in
            switch sort {
            case .size:
                if lhs.totalSizeBytes != rhs.totalSizeBytes { return lhs.totalSizeBytes > rhs.totalSizeBytes }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .lastUsed:
                return (lhs.lastUsedAt ?? .distantPast) < (rhs.lastUsedAt ?? .distantPast)
            }
        }
    }

    private var selectedApp: MacCleanerAppInfo? {
        if let selectedAppID, let match = filteredApps.first(where: { $0.id == selectedAppID }) {
            return match
        }
        return filteredApps.first
    }

    private var checkedApps: [MacCleanerAppInfo] {
        store.apps.filter { checkedAppIDs.contains($0.id) }
    }

    private var checkedTotalBytes: UInt64 {
        checkedApps.reduce(0) { $0 &+ $1.totalSizeBytes }
    }

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topControlsBar

            if activeTab == .apps {
                filterAndSortBar
            }

            if let dropNotice {
                Text(dropNotice)
                    .font(.system(size: 11))
                    .foregroundStyle(NotchPalette.accent)
            }

            if activeTab == .leftovers {
                MacCleanerOrphanGroupsView(store: store)
            } else {
                appsContent
            }
        }
        .onAppear {
            if !store.hasScannedApps && !store.isScanning && !store.isScanningApps {
                store.scanApplicationsOnly()
            }
            syncSelectionForCurrentApp()
        }
        .onChange(of: selectedApp?.id) { _, _ in syncSelectionForCurrentApp() }
        .onChange(of: selectedApp?.associatedFiles) { _, _ in pruneStaleAssociatedSelection() }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleAppDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(NotchPalette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(NotchPalette.accentSurface.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        Label("Отпустите .app для поиска всех его кэшей и остатков", systemImage: "arrow.down.app")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(NotchPalette.accent)
                    }
                    .allowsHitTesting(false)
            }
        }
    }

    private var topControlsBar: some View {
        HStack(spacing: 10) {
            Picker("Режим деинсталлятора", selection: $activeTab) {
                ForEach(SubTab.allCases) { tab in
                    Text(tab == .leftovers && !store.orphanGroups.isEmpty
                        ? "\(tab.title) (\(store.orphanGroups.count))"
                        : tab.title)
                        .tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)

            Spacer()

            if activeTab == .apps {
                Button(action: pickExternalApp) {
                    Label("Выбрать .app…", systemImage: "plus.app")
                        .font(.system(size: 11.5))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Указать любое приложение .app на диске для поиска всех его остатков")

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(NotchPalette.muted)
                    TextField("Поиск приложения…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 9)
                .frame(width: 185, height: 28)
                .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                }
            }
        }
    }

    private var filterAndSortBar: some View {
        HStack(spacing: 8) {
            ForEach(MacCleanerAppFilter.allCases) { item in
                let isSelected = filter == item
                Button { filter = item } label: {
                    Text(item.title)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .padding(.horizontal, 10)
                        .frame(height: 24)
                        .background(isSelected ? NotchPalette.accentSurface : NotchPalette.raised, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(isSelected ? NotchPalette.accentBorder : NotchPalette.border, lineWidth: 0.75)
                        }
                        .foregroundStyle(isSelected ? NotchPalette.accent : NotchPalette.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 6)

            Picker("Сортировка", selection: $sort) {
                ForEach(MacCleanerAppSort.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .labelsHidden()
            .frame(width: 150)
            .controlSize(.small)
        }
    }

    @ViewBuilder
    private var appsContent: some View {
        if store.isScanningApps && store.apps.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("Ищем приложения, кэши, настройки и контейнеры…")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(NotchPalette.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 260)
        } else if filteredApps.isEmpty {
            ContentUnavailableView(
                "Приложения не найдены",
                systemImage: "square.stack.3d.up",
                description: Text("Перетащите сюда .app или измените фильтр поиска.")
            )
            .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            HStack(alignment: .top, spacing: 14) {
                MacCleanerAppListColumn(
                    apps: filteredApps,
                    selectedAppID: selectedApp?.id,
                    checkedAppIDs: $checkedAppIDs,
                    checkedApps: checkedApps,
                    checkedTotalBytes: checkedTotalBytes,
                    isCleaning: store.isCleaning,
                    cardBackground: cardBackground,
                    onSelectApp: { app in
                        selectedAppID = app.id
                        syncSelectionForCurrentApp()
                    },
                    onRequestBatchDelete: {
                        store.pendingConfirmation = MacCleanerUninstallerConfirmations.batchRequest(
                            targets: checkedApps,
                            totalBytes: checkedTotalBytes,
                            store: store,
                            onClearSelection: { checkedAppIDs.removeAll() }
                        )
                    }
                )

                if let app = selectedApp {
                    MacCleanerAppDetailCard(
                        store: store,
                        app: app,
                        includeBundle: $includeBundle,
                        selectedAssociatedIDs: $selectedAssociatedIDs,
                        onRequestAction: { kind in
                            store.pendingConfirmation = MacCleanerUninstallerConfirmations.appActionRequest(
                                app: app,
                                kind: kind,
                                includeBundle: includeBundle,
                                selectedAssociatedIDs: selectedAssociatedIDs,
                                store: store
                            )
                        }
                    )
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    private func syncSelectionForCurrentApp() {
        guard let app = selectedApp else {
            selectedAssociatedIDs = []
            return
        }
        includeBundle = true
        selectedAssociatedIDs = Set(app.removableAssociatedFiles.filter { !$0.isExtraMatch }.map(\.id))
    }

    private func pruneStaleAssociatedSelection() {
        guard let app = selectedApp else {
            selectedAssociatedIDs = []
            return
        }
        let validIDs = Set(app.removableAssociatedFiles.map(\.id))
        selectedAssociatedIDs.formIntersection(validIDs)
    }

    private func pickExternalApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Проанализировать"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        inspectExternal(url)
    }

    private func handleAppDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else {
                url = item as? URL
            }
            guard let appURL = url, appURL.pathExtension.lowercased() == "app" else { return }
            Task { @MainActor in
                inspectExternal(appURL)
            }
        }
        return true
    }

    private func inspectExternal(_ url: URL) {
        dropNotice = nil
        Task {
            if let inspected = await store.inspectExternalApp(at: url) {
                activeTab = .apps
                filter = .all
                searchQuery = ""
                selectedAppID = inspected.id
                syncSelectionForCurrentApp()
                dropNotice = "Проанализировано: \(inspected.name) (найдено связанных объектов: \(inspected.associatedFiles.count))"
            } else {
                dropNotice = "Это системное или защищённое приложение — удаление заблокировано политикой безопасности."
            }
        }
    }
}
