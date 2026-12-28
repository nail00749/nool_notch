import AppKit
import SwiftUI

enum MacCleanerAppActionKind: Equatable {
    case uninstallSelected
    case resetApp
    case cleanCachesOnly
}

struct MacCleanerAppDetailCard: View {
    @ObservedObject var store: MacCleanerStore
    let app: MacCleanerAppInfo
    @Binding var includeBundle: Bool
    @Binding var selectedAssociatedIDs: Set<String>
    let onRequestAction: (MacCleanerAppActionKind) -> Void

    @State private var extraSearchQuery = ""
    @State private var isSearchingExtra = false
    @State private var extraSearchFeedback: String?
    @Environment(\.colorScheme) private var colorScheme

    private var cardBackground: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.045)
            : Color(nsColor: .controlBackgroundColor)
    }

    private var isRunning: Bool { store.isApplicationRunning(app) }

    private var selectedAssociatedBytes: UInt64 {
        app.removableAssociatedFiles
            .filter { selectedAssociatedIDs.contains($0.id) }
            .reduce(0) { $0 &+ $1.sizeBytes }
    }

    private var totalSelectedBytes: UInt64 {
        (includeBundle ? app.bundleSizeBytes : 0) &+ selectedAssociatedBytes
    }

    private var selectedRemovableCount: Int {
        (includeBundle ? 1 : 0)
            + app.removableAssociatedFiles.filter { selectedAssociatedIDs.contains($0.id) }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            appHeader
            sizeBreakdownStrip

            if isRunning {
                runningWarningBanner
            }

            MacCleanerAppFilesTree(
                app: app,
                includeBundle: $includeBundle,
                selectedAssociatedIDs: $selectedAssociatedIDs,
                revealInFinder: store.revealInFinder
            )

            extraKeywordSearchBar
            actionButtonsBar
        }
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(NotchPalette.border, lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .onChange(of: app.id) { _, _ in
            extraSearchQuery = ""
            extraSearchFeedback = nil
        }
    }

    private var appHeader: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.bundleURL.path))
                .resizable()
                .scaledToFit()
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(1)
                    if app.isAppStore {
                        Text("App Store")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(NotchPalette.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(NotchPalette.accentSurface, in: Capsule())
                    }
                }
                HStack(spacing: 5) {
                    if let version = app.version { Text("v\(version)") }
                    if let bundleID = app.bundleIdentifier {
                        if app.version != nil { Text("·") }
                        Text(bundleID)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button { store.revealInFinder(app.bundleURL) } label: {
                Label("Finder", systemImage: "folder")
                    .font(.system(size: 11))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }

    private var sizeBreakdownStrip: some View {
        HStack(spacing: 14) {
            breakdownMetric(label: "Всего", value: MacCleanerByteFormatter.string(app.totalSizeBytes), accent: true)
            breakdownMetric(label: "Пакет .app", value: MacCleanerByteFormatter.string(app.bundleSizeBytes))
            breakdownMetric(label: "Кэш и логи", value: MacCleanerByteFormatter.string(app.cacheSizeBytes))
            breakdownMetric(label: "Связанных", value: "\(app.associatedFiles.count) шт.")
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func breakdownMetric(label: String, value: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(NotchPalette.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(accent ? NotchPalette.accent : NotchPalette.text)
        }
    }

    private var runningWarningBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Color.signalAmber)
            Text("Приложение сейчас запущено. Завершите его, чтобы удалить кэши, настройки и .app без ошибок.")
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
            Spacer()
            Button("Завершить") { store.quitApplication(app) }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(10)
        .background(Color.signalAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.signalAmber.opacity(0.32), lineWidth: 0.75)
        }
    }

    private var extraKeywordSearchBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(NotchPalette.secondary)
                TextField("Доп. поиск остатков в ~/Library (например, vendor или имя)…", text: $extraSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                    .onSubmit(runExtraSearch)
                Button("Найти", action: runExtraSearch)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(extraSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 || isSearchingExtra)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(NotchPalette.raised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(NotchPalette.border, lineWidth: 0.75)
            }

            if let extraSearchFeedback {
                Text(extraSearchFeedback)
                    .font(.system(size: 10.5))
                    .foregroundStyle(NotchPalette.secondary)
            }
        }
    }

    private var actionButtonsBar: some View {
        HStack(spacing: 8) {
            if !app.cacheFiles.isEmpty {
                Button {
                    onRequestAction(.cleanCachesOnly)
                } label: {
                    Label("Очистить кэш (\(MacCleanerByteFormatter.string(app.cacheSizeBytes)))", systemImage: "archivebox")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(isRunning || store.isCleaning)
                .help("Удалит только кэши и логи этого приложения, сохранив настройки и само .app")
            }

            if !app.removableAssociatedFiles.isEmpty {
                Button {
                    onRequestAction(.resetApp)
                } label: {
                    Label("Сбросить", systemImage: "arrow.counterclockwise")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .disabled(selectedAssociatedIDs.isEmpty || isRunning || store.isCleaning)
                .help("Сбросит настройки и данные приложения, оставив само .app")
            }

            Spacer()

            Button {
                onRequestAction(.uninstallSelected)
            } label: {
                Label(
                    includeBundle
                        ? "Удалить (\(MacCleanerByteFormatter.string(totalSelectedBytes)))"
                        : "Удалить выбранное (\(MacCleanerByteFormatter.string(totalSelectedBytes)))",
                    systemImage: "trash"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 14)
                .frame(height: 32)
                .background(Color.signalCoral, in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
            }
            .buttonStyle(NotchButtonStyle())
            .disabled(selectedRemovableCount == 0 || isRunning || store.isCleaning)
        }
    }

    private func runExtraSearch() {
        let query = extraSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.count >= 3 else { return }
        isSearchingExtra = true
        extraSearchFeedback = nil
        Task {
            let found = await store.searchExtraRelatedFiles(for: app, query: query)
            isSearchingExtra = false
            extraSearchFeedback = found.isEmpty
                ? "По запросу «\(query)» новых остатков в ~/Library не найдено."
                : "Найдено дополнительно: \(found.count) шт. Отметьте нужные галочками выше."
        }
    }
}
