import SwiftUI

struct NotchSettingsView: View {
    @ObservedObject private var modules: AppModuleStore
    @ObservedObject var model: NotchViewModel
    @ObservedObject var settings: NotchVisualSettings
    @ObservedObject var customizationSettings: NotchCustomizationSettings
    @ObservedObject var displaySettings: NotchDisplaySettings
    @ObservedObject var launchAtLogin: LaunchAtLoginManager
    let launcher: LauncherWindowCoordinator
    @ObservedObject var dockSettings: DockPreferences
    let dockFeature: DockFeatureModel?
    let lidEffect: LidEffectController
    let liveWallpaper: LiveWallpaperController
    let systemMonitor: SystemMonitorStore

    @State private var selectedSection: NotchSettingsSection
    @State private var swipeTranslation: CGFloat = 0
    @StateObject private var codeReviewIntegrations = CodeReviewIntegrationStore()
    @StateObject private var updateProvider = AppUpdateProvider()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var carouselAnimation: Animation {
        reduceMotion
            ? .linear(duration: 0.01)
            : .interpolatingSpring(stiffness: 260, damping: 32)
    }

    private var visibleSections: [NotchSettingsSection] {
        NotchSettingsSection.allCases.filter { section in
            section.moduleID.map(modules.isEnabled) ?? true
        }
    }

    init(
        model: NotchViewModel,
        settings: NotchVisualSettings,
        customizationSettings: NotchCustomizationSettings,
        displaySettings: NotchDisplaySettings,
        launchAtLogin: LaunchAtLoginManager,
        launcher: LauncherWindowCoordinator,
        dockSettings: DockPreferences,
        dockFeature: DockFeatureModel? = nil,
        lidEffect: LidEffectController,
        liveWallpaper: LiveWallpaperController,
        systemMonitor: SystemMonitorStore,
        initialSection: NotchSettingsSection = .general
    ) {
        self.model = model
        self.modules = model.modules
        self.settings = settings
        self.customizationSettings = customizationSettings
        self.displaySettings = displaySettings
        self.launchAtLogin = launchAtLogin
        self.launcher = launcher
        self.dockSettings = dockSettings
        self.dockFeature = dockFeature
        self.lidEffect = lidEffect
        self.liveWallpaper = liveWallpaper
        self.systemMonitor = systemMonitor
        let availableSection = initialSection.moduleID.map(model.modules.isEnabled) == false
            ? NotchSettingsSection.modules : initialSection
        _selectedSection = State(initialValue: availableSection)
    }

    var body: some View {
        HStack(spacing: 0) {
            NotchSettingsSidebar(
                visibleSections: visibleSections,
                selectedSection: selectedSection,
                onSelect: selectSection
            )

            Rectangle()
                .fill(NotchPalette.separator)
                .frame(width: 1)

            SwipeCarousel(
                items: visibleSections,
                selection: selectedSection,
                translation: swipeTranslation,
                retainedRadius: visibleSections.count
            ) { section in
                sectionPage(section)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 780, idealWidth: 880, minHeight: 620, idealHeight: 740)
        .background(.regularMaterial)
        .foregroundStyle(NotchPalette.text)
        .tint(NotchPalette.accent)
        .background {
            HorizontalSwipeMonitor(
                onChanged: updateSwipe,
                onThresholdReached: commitSwipe,
                onEnded: finishSwipe
            )
        }
        .onChange(of: selectedSection) { old, new in
            launcher.settings.isRecordingShortcut = false
            if old == .lidEffect { lidEffect.cancelPreview() }
            if old == .integrations { codeReviewIntegrations.stop() }
            if new == .integrations { refreshCodeReviewIntegrations() }
        }
        .onChange(of: modules.enabledModules) { _, _ in
            if !modules.isEnabled(.agentInbox) { codeReviewIntegrations.stop() }
            if let moduleID = selectedSection.moduleID, !modules.isEnabled(moduleID) {
                swipeTranslation = 0
                selectedSection = .modules
            }
        }
        .onAppear {
            launchAtLogin.refresh()
            if let moduleID = selectedSection.moduleID, !modules.isEnabled(moduleID) {
                selectedSection = .modules
            }
            if modules.isEnabled(.quotas) { model.refreshAllQuotaProviders() }
            if modules.isEnabled(.music) { model.refreshNowPlaying() }
            if selectedSection == .integrations { refreshCodeReviewIntegrations() }
        }
        .onDisappear { codeReviewIntegrations.stop() }
    }

    private func selectSection(_ section: NotchSettingsSection) {
        guard section != selectedSection else { return }
        withAnimation(carouselAnimation) {
            swipeTranslation = 0
            selectedSection = section
        }
    }

    private func updateSwipe(_ distance: CGFloat) {
        guard reduceMotion == false else { return }
        let direction: HorizontalSwipeDirection = distance > 0 ? .next : .previous
        let resistance: CGFloat = targetSection(direction) == nil ? 0.16 : 1
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            swipeTranslation = -distance * resistance
        }
    }

    private func finishSwipe(_ direction: HorizontalSwipeDirection?) {
        guard let direction, let target = targetSection(direction) else {
            withAnimation(carouselAnimation) {
                swipeTranslation = 0
            }
            return
        }

        withAnimation(carouselAnimation) {
            swipeTranslation = 0
            selectedSection = target
        }
    }

    private func commitSwipe(_ direction: HorizontalSwipeDirection) -> Bool {
        guard targetSection(direction) != nil else { return false }
        NotchHaptics.selectionChanged()
        return true
    }

    private func targetSection(_ direction: HorizontalSwipeDirection) -> NotchSettingsSection? {
        let sections = visibleSections
        guard let currentIndex = sections.firstIndex(of: selectedSection) else { return nil }

        let nextIndex = direction == .next ? currentIndex + 1 : currentIndex - 1
        guard sections.indices.contains(nextIndex) else { return nil }
        return sections[nextIndex]
    }

    private func sectionPage(_ section: NotchSettingsSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            pageHeader(section)

            ScrollView {
                sectionContent(section)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func pageHeader(_ section: NotchSettingsSection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section.title)
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(NotchPalette.text)
            Text(section.subtitle)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .padding(.bottom, 18)
    }

    @ViewBuilder
    private func sectionContent(_ section: NotchSettingsSection) -> some View {
        if let moduleID = section.moduleID, !modules.isEnabled(moduleID) {
            EmptyView()
        } else {
            switch section {
            case .general:
                NotchGeneralSettingsSection(
                    model: model,
                    settings: settings,
                    launchAtLogin: launchAtLogin
                )
            case .notch:
                NotchCustomizationSettingsView(
                    settings: customizationSettings,
                    model: model,
                    modules: modules,
                    displaySettings: displaySettings,
                    gestureSettings: .shared
                )
            case .modules:
                AppModulesSettingsView(modules: modules, openSettings: selectSection)
            case .permissions:
                SystemPermissionsView()
            case .gestures:
                NotchGestureSettingsView(settings: .shared)
            case .lidEffect:
                LidEffectSettingsView(controller: lidEffect)
            case .liveWallpaper:
                LiveWallpaperSettingsView(controller: liveWallpaper, model: model)
            case .systemMonitor:
                SystemMonitorSettingsView(store: systemMonitor)
            case .launcher:
                LauncherSettingsView(
                    modules: modules,
                    settings: launcher.settings,
                    clipboard: launcher.model.clipboard,
                    aiChat: launcher.model.aiChat,
                    windowShortcuts: launcher.windowShortcuts,
                    open: launcher.show
                )
            case .dock:
                DockSettingsView(settings: dockSettings, feature: dockFeature)
            case .fileConversion:
                FinderConversionSettingsView()
            case .displays:
                NotchDisplaysSettingsSection(
                    model: model,
                    modules: modules,
                    settings: settings,
                    displaySettings: displaySettings
                )
            case .updates:
                NotchUpdatesSettingsSection(updateProvider: updateProvider)
            case .limits:
                NotchLimitsSettingsSection(model: model)
            case .integrations:
                NotchIntegrationsSettingsSection(
                    codeReviewIntegrations: codeReviewIntegrations,
                    onRefreshCodeReview: refreshCodeReviewIntegrations
                )
            case .music:
                NotchMusicSettingsSection(model: model)
            case .jira:
                VStack(spacing: 12) {
                    SettingsCard(title: "Подключение", icon: "key.horizontal") {
                        JiraConnectionSettingsView(model: model)
                    }
                    JiraPinnedSettingsView(model: model)
                }
            case .nooLLink:
                NooLLinkSettingsView(service: NooLLinkService.shared)
            }
        }
    }

    private func refreshCodeReviewIntegrations() {
        guard selectedSection == .integrations, modules.isEnabled(.agentInbox) else {
            codeReviewIntegrations.stop()
            return
        }
        codeReviewIntegrations.refresh(
            workspacePaths: model.codeReviewSessions.compactMap(\.workspacePath)
        )
    }
}
