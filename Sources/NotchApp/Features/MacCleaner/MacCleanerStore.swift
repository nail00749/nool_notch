import AppKit
import Combine
import Foundation

@MainActor
final class MacCleanerStore: ObservableObject {
    static let shared = MacCleanerStore()

    @Published var selectedSection: MacCleanerSection = .overview
    @Published var diskOverview: MacCleanerDiskOverview?
    @Published var items: [MacCleanerItem] = []
    @Published var apps: [MacCleanerAppInfo] = []
    @Published var orphanGroups: [MacCleanerOrphanGroup] = []
    @Published var selectedItemIDs: Set<String> = []
    @Published var skippedPermissionPaths: [String] = []
    @Published var isScanning = false
    @Published var isScanningApps = false
    @Published var hasScannedApps = false
    @Published var isCleaning = false
    @Published var isPostCleanRescanning = false
    @Published var scanStatusText = ""
    @Published var scanProgress: Double = 0
    @Published var cleanProgressText = ""
    @Published var cleanProgress: Double = 0
    @Published var cleanCurrentIndex = 0
    @Published var cleanTotalCount = 0
    @Published var cleanCurrentItemTitle = ""
    @Published var cleanFreedSoFarBytes: UInt64 = 0
    @Published var lastScanDate: Date?
    @Published var lastCleanReport: MacCleanerCleanReport?
    @Published var pendingConfirmation: MacCleanerConfirmRequest?
    @Published var history: [MacCleanerHistoryEntry] = []
    @Published var hasFullDiskAccess = false
    @Published var runningAppsVersion = 0

    let preferences: MacCleanerPreferences
    let homeDirectory: URL
    let systemLibraryDirectory: URL
    let userApplicationsDirectories: [URL]?
    let installedLookupDirectories: [URL]?
    let historyURL: URL
    private let deleteAction: MacCleanerExecutor.DeleteAction?
    let diskOverviewProvider: @Sendable () -> MacCleanerDiskOverview?
    let runningAppCheck: @MainActor (MacCleanerAppInfo) -> Bool

    var scanTask: Task<Void, Never>?
    var appsScanTask: Task<Void, Never>?
    private var cleanTask: Task<Void, Never>?
    var historyPersistenceTask: Task<Void, Never>?
    var scanGeneration = 0
    private(set) var isStopped = false
    private var workspaceObservers: [NSObjectProtocol] = []

    init(
        preferences: MacCleanerPreferences = .shared,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        systemLibraryDirectory: URL = URL(fileURLWithPath: "/Library", isDirectory: true),
        userApplicationsDirectories: [URL]? = nil,
        installedLookupDirectories: [URL]? = nil,
        historyURL: URL = MacCleanerHistoryPersistence.defaultURL,
        deleteAction: MacCleanerExecutor.DeleteAction? = nil,
        diskOverviewProvider: @escaping @Sendable () -> MacCleanerDiskOverview? = { MacCleanerFileSizer.diskOverview() },
        runningAppCheck: (@MainActor (MacCleanerAppInfo) -> Bool)? = nil
    ) {
        self.preferences = preferences
        self.homeDirectory = homeDirectory
        self.systemLibraryDirectory = systemLibraryDirectory
        self.userApplicationsDirectories = userApplicationsDirectories
        self.installedLookupDirectories = installedLookupDirectories
        self.historyURL = historyURL
        self.deleteAction = deleteAction
        self.diskOverviewProvider = diskOverviewProvider
        self.runningAppCheck = runningAppCheck ?? Self.defaultIsApplicationRunning
        self.history = MacCleanerHistoryPersistence.load(from: historyURL)
        self.diskOverview = diskOverviewProvider()
    }

    var totalFreedAllTimeBytes: UInt64 {
        history.reduce(0) { $0 &+ $1.freedBytes }
    }

    var totalScannedBytes: UInt64 {
        items.reduce(0) { $0 &+ $1.sizeBytes }
    }

    var selectedItems: [MacCleanerItem] {
        items.filter { selectedItemIDs.contains($0.id) }
    }

    var selectedTotalBytes: UInt64 {
        selectedItems.reduce(0) { $0 &+ $1.sizeBytes }
    }

    func items(for section: MacCleanerSection) -> [MacCleanerItem] {
        items.filter { $0.category.section == section }
    }

    func totalBytes(for section: MacCleanerSection) -> UInt64 {
        items(for: section).reduce(0) { $0 &+ $1.sizeBytes }
    }

    func selectedBytes(for section: MacCleanerSection) -> UInt64 {
        items(for: section)
            .filter { selectedItemIDs.contains($0.id) }
            .reduce(0) { $0 &+ $1.sizeBytes }
    }

    func resume() {
        isStopped = false
        startObservingRunningApps()
        refreshEnvironmentStatus()
    }

    func refreshEnvironmentStatus() {
        diskOverview = diskOverviewProvider()
        runningAppsVersion &+= 1
        Task.detached(priority: .utility) {
            let fda = SystemPermissionsModel.fullDiskAccessStatus() == .granted
            await MainActor.run { [weak self] in
                self?.hasFullDiskAccess = fda
            }
        }
    }

    func startFullScan(preserveCleanReport: Bool = false) {
        guard !isCleaning, !isStopped else { return }
        scanTask?.cancel()
        appsScanTask?.cancel()
        appsScanTask = nil
        isScanningApps = false

        let preservedUncheckedSafeIDs: Set<String> = preserveCleanReport
            ? Set(items.filter { $0.safety == .safe && !selectedItemIDs.contains($0.id) }.map(\.id))
            : []

        scanGeneration += 1
        let generation = scanGeneration
        isScanning = true
        scanProgress = 0.05
        scanStatusText = preserveCleanReport
            ? "Обновляем данные диска и остатки после очистки…"
            : "Подготовка к сканированию…"
        if !preserveCleanReport {
            lastCleanReport = nil
            isPostCleanRescanning = false
        }

        let home = homeDirectory
        let sysLib = systemLibraryDirectory
        let exclusions = preferences.customExclusions
        let retention = preferences.messengerRetention
        let minBytes = preferences.largeFileMinBytes
        let minAgeDays = preferences.largeFileMinAgeDays
        let userAppDirs = userApplicationsDirectories
        let lookupDirs = installedLookupDirectories
        let runningIDs = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        let diskProvider = diskOverviewProvider

        let updateStatus: @Sendable (Double, String) -> Void = { [weak self] progress, text in
            let store = self
            Task { @MainActor in
                guard let store, store.scanGeneration == generation else { return }
                store.scanProgress = progress
                store.scanStatusText = text
            }
        }

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let store = self
            do {
                let junkScanner = MacCleanerJunkScanner(
                    homeDirectory: home,
                    customExclusions: exclusions,
                    messengerRetention: retention
                )
                updateStatus(0.15, "Сканирование кэшей, логов и инструментов разработчика…")
                let junkOutput = try junkScanner.scan { message in
                    updateStatus(0.32, message)
                }

                try Task.checkCancellation()
                let largeScanner = MacCleanerLargeFileScanner(
                    homeDirectory: home,
                    minBytes: minBytes,
                    minAgeDays: minAgeDays,
                    customExclusions: exclusions
                )
                updateStatus(0.55, "Поиск крупных и старых файлов…")
                let largeItems = try largeScanner.scan { message in
                    updateStatus(0.68, message)
                }

                try Task.checkCancellation()
                let appScanner = MacCleanerAppScanner(
                    homeDirectory: home,
                    systemLibraryDirectory: sysLib,
                    userApplicationsDirectories: userAppDirs,
                    installedLookupDirectories: lookupDirs,
                    customExclusions: exclusions,
                    runningBundleIdentifiers: runningIDs
                )
                updateStatus(0.80, "Анализ приложений и хвостов удалённых программ…")
                let appOutput = try appScanner.scan { message in
                    updateStatus(0.92, message)
                }

                try Task.checkCancellation()
                let allItems = junkOutput.items + largeItems + appOutput.leftovers
                let disk = diskProvider()
                let fda = SystemPermissionsModel.fullDiskAccessStatus() == .granted

                await MainActor.run {
                    guard let store, store.scanGeneration == generation, !store.isStopped else { return }
                    store.items = allItems
                    store.apps = appOutput.apps
                    store.orphanGroups = appOutput.orphanGroups
                    store.hasScannedApps = true
                    store.skippedPermissionPaths = junkOutput.skippedPermissionPaths
                    store.diskOverview = disk
                    store.hasFullDiskAccess = fda
                    store.selectedItemIDs = Set(
                        allItems
                            .filter {
                                $0.safety == .safe
                                    && $0.category != .largeFiles
                                    && !preservedUncheckedSafeIDs.contains($0.id)
                            }
                            .map(\.id)
                    )
                    store.lastScanDate = .now
                    store.scanProgress = 1.0
                    store.scanStatusText = ""
                    store.isScanning = false
                    store.isPostCleanRescanning = false
                }
            } catch is CancellationError {
                await MainActor.run {
                    guard let store, store.scanGeneration == generation else { return }
                    store.isScanning = false
                    store.isPostCleanRescanning = false
                    store.scanStatusText = ""
                }
            } catch {
                await MainActor.run {
                    guard let store, store.scanGeneration == generation else { return }
                    store.isScanning = false
                    store.isPostCleanRescanning = false
                    store.scanStatusText = "Ошибка сканирования: \(error.localizedDescription)"
                }
            }
        }
    }

    func cancelScan() {
        scanGeneration += 1
        scanTask?.cancel()
        scanTask = nil
        appsScanTask?.cancel()
        appsScanTask = nil
        isScanning = false
        isScanningApps = false
        isPostCleanRescanning = false
        scanStatusText = ""
    }

    func stop() {
        isStopped = true
        pendingConfirmation = nil
        stopObservingRunningApps()
        cancelScan()
    }

    func waitForOperations() async {
        await cleanTask?.value
        await scanTask?.value
        await appsScanTask?.value
        await historyPersistenceTask?.value
    }

    func persistHistorySnapshot(_ snapshot: [MacCleanerHistoryEntry]) {
        let historyFile = historyURL
        let previous = historyPersistenceTask
        historyPersistenceTask = Task.detached(priority: .utility) {
            await previous?.value
            MacCleanerHistoryPersistence.save(snapshot, to: historyFile)
        }
    }

    func executeCleanup(
        targets: [MacCleanerExecutionTarget],
        mode: MacCleanerDeletionMode,
        summary: String,
        rescanAfterClean: Bool = true,
        onComplete: @escaping @MainActor (MacCleanerCleanReport) -> Void
    ) {
        cancelScan()
        isCleaning = true
        isPostCleanRescanning = false
        cleanProgress = 0.04
        cleanCurrentIndex = 0
        cleanTotalCount = targets.count
        cleanCurrentItemTitle = targets.first?.title ?? ""
        cleanFreedSoFarBytes = 0
        cleanProgressText = "Подготовка к очистке…"

        let executor = MacCleanerExecutor(
            homeDirectory: homeDirectory,
            customExclusions: preferences.customExclusions,
            deleteAction: deleteAction
        )
        let diskProvider = diskOverviewProvider

        let updateCleanProgress: @Sendable (Int, Int, String, UInt64) -> Void = { [weak self] current, total, title, freedSoFar in
            let store = self
            Task { @MainActor in
                guard let store else { return }
                store.cleanCurrentIndex = current
                store.cleanTotalCount = total
                store.cleanCurrentItemTitle = title
                store.cleanFreedSoFarBytes = freedSoFar
                store.cleanProgress = total > 0 ? min(0.95, Double(current) / Double(total)) : 0.95
                store.cleanProgressText = "Очистка \(current) из \(total): \(title)"
            }
        }

        cleanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let store = self
            let report = executor.execute(targets: targets, mode: mode, progress: updateCleanProgress)
            let updatedDisk = diskProvider()

            await MainActor.run {
                guard let store else { return }
                onComplete(report)
                store.lastCleanReport = report
                store.diskOverview = updatedDisk
                store.cleanProgress = 1.0
                store.cleanFreedSoFarBytes = report.freedBytes
                store.isCleaning = false
                store.cleanProgressText = ""
                if report.cleanedItemsCount > 0 {
                    let entry = MacCleanerHistoryEntry(
                        id: UUID(),
                        date: report.completedAt,
                        freedBytes: report.freedBytes,
                        itemCount: report.cleanedItemsCount,
                        deletionMode: report.deletionMode,
                        summary: summary
                    )
                    store.history.insert(entry, at: 0)
                    if store.history.count > MacCleanerHistoryPersistence.maxEntries {
                        store.history = Array(store.history.prefix(MacCleanerHistoryPersistence.maxEntries))
                    }
                    store.persistHistorySnapshot(store.history)
                }
                if rescanAfterClean, !store.isStopped, report.cleanedItemsCount > 0 {
                    store.isPostCleanRescanning = true
                    if store.lastScanDate != nil {
                        store.startFullScan(preserveCleanReport: true)
                    } else {
                        store.scanApplicationsOnly(preserveCleanReport: true)
                    }
                }
            }
        }
    }

    private func startObservingRunningApps() {
        guard workspaceObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.runningAppsVersion &+= 1
                }
            }
        }
    }

    private func stopObservingRunningApps() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private static func defaultIsApplicationRunning(_ app: MacCleanerAppInfo) -> Bool {
        if let bundleID = app.bundleIdentifier, !bundleID.isEmpty {
            return !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        }
        return NSWorkspace.shared.runningApplications.contains { $0.bundleURL == app.bundleURL }
    }
}
