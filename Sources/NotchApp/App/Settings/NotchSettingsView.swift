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
    let openMacCleaner: () -> Void

    @State private var selectedSection: NotchSettingsSection
    @StateObject private var codeReviewIntegrations = CodeReviewIntegrationStore()
    @StateObject private var updateProvider = AppUpdateProvider()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var visibleSections: [NotchSettingsSection] {
        NotchSettingsSection.allCases.filter { section in
            section.moduleID.map(modules.isEnabled) ?? true
        }
    }

    private var detailBackground: Color {
        colorScheme == .dark
            ? Color(red: 0.082, green: 0.090, blue: 0.110)
            : Color(nsColor: .windowBackgroundColor)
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
        openMacCleaner: @escaping () -> Void = {},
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
        self.openMacCleaner = openMacCleaner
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

            sectionPage(selectedSection)
                .id(selectedSection)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(detailBackground)
        }
        .frame(minWidth: 760, idealWidth: 940, minHeight: 560, idealHeight: 680)
        .foregroundStyle(NotchPalette.text)
        .tint(NotchPalette.accent)
        .onChange(of: selectedSection) { old, new in
            launcher.settings.isRecordingShortcut = false
            if old == .lidEffect { lidEffect.cancelPreview() }
            if old == .integrations { codeReviewIntegrations.stop() }
            if new == .integrations { refreshCodeReviewIntegrations() }
        }
        .onChange(of: modules.enabledModules) { _, _ in
            if !modules.isEnabled(.agentInbox) { codeReviewIntegrations.stop() }
            if let moduleID = selectedSection.moduleID, !modules.isEnabled(moduleID) {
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
        if reduceMotion {
            selectedSection = section
        } else {
            withAnimation(.easeOut(duration: 0.14)) {
                selectedSection = section
            }
        }
    }

    private func sectionPage(_ section: NotchSettingsSection) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            pageHeader(section)

            Rectangle()
                .fill(NotchPalette.separator)
                .frame(height: 1)

            ScrollView {
                sectionContent(section)
                    .frame(maxWidth: 680, alignment: .leading)
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
                    .padding(.bottom, 28)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollIndicators(.automatic)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func pageHeader(_ section: NotchSettingsSection) -> some View {
        HStack(spacing: 12) {
            Image(systemName: section.iconName)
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
                Text(section.title)
                    .font(.system(size: 19, weight: .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(NotchPalette.text)
                Text(section.subtitle)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(NotchPalette.secondary)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 24)
        .padding(.bottom, 16)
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
            case .macCleaner:
                MacCleanerSettingsView(store: .shared, openCleaner: openMacCleaner)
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
            case .calendar:
                CalendarSettingsView(
                    store: .shared,
                    onRefreshCalendar: model.refreshCalendar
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
            case .homeAssistant:
                HomeAssistantSettingsView(store: model.homeAssistant)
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
