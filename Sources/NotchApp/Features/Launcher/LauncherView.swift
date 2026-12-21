import AppKit
import SwiftUI

struct LauncherView: View {
    @ObservedObject var model: LauncherModel
    let activate: (LauncherResult, Bool) -> Void
    let reveal: (LauncherResult) -> Void
    let close: () -> Void
    let openSettings: () -> Void
    let focusInput: () -> Void
    let requestSelectionAccess: () -> Void
    let pasteAIResponse: (String) -> Void
    let chooseAttachments: () -> Void
    let openWindowLayouts: () -> Void
    let openWorkspaces: () -> Void
    let captureScreenText: () -> Void
    let openMirror: () -> Void
    let openSpeedTest: () -> Void
    let performAction: (LauncherResultAction, LauncherResult) -> Void

    static let compactHeight: CGFloat = 98
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @MainActor
    static func isCompactEmpty(model: LauncherModel) -> Bool {
        model.category == .all
            && model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.showsQuickAI
            && model.actionResult == nil
            && model.jiraActionDestination == nil
            && model.selectedNoolEvent == nil
            && model.message == nil
    }

    private var isCompactEmpty: Bool {
        Self.isCompactEmpty(model: model)
    }

    var body: some View {
        GeometryReader { proxy in
            let fullHeight = max(Self.compactHeight, proxy.size.height)
            let targetHeight = isCompactEmpty ? Self.compactHeight : fullHeight
            VStack(spacing: 0) {
                headerSection
                    .transaction { $0.animation = nil }

                if !isCompactEmpty {
                    expandedBody
                        .transition(.opacity)
                }
            }
            .frame(width: proxy.size.width, height: fullHeight, alignment: .top)
            .modifier(ObsidianAnimatedHeightModifier(height: targetHeight, cornerRadius: 20, tintOpacity: 0.72))
            .frame(width: proxy.size.width, height: fullHeight, alignment: .top)
            .animation(
                reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.88),
                value: isCompactEmpty
            )
        }
        .foregroundStyle(ObsidianTheme.textPrimary)
        .tint(ObsidianTheme.mint)
        .preferredColorScheme(.dark)
        .onChange(of: model.category) { _, _ in focusInput() }
    }

    private var headerSection: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ZStack {
                    if model.isSearching && model.category != .ai {
                        ProgressView().controlSize(.small).accessibilityLabel("Поиск")
                    } else {
                        Image(systemName: model.category == .ai ? "sparkles" : "magnifyingglass")
                            .font(.system(size: model.category == .ai ? 18 : 20, weight: .medium))
                            .foregroundStyle(
                                model.category == .ai || !model.query.isEmpty
                                    ? ObsidianTheme.mint
                                    : ObsidianTheme.textSecondary
                            )
                    }
                }
                .frame(width: 24, height: 24)
                if model.category == .ai {
                    Text("NooL AI").font(.system(size: 17, weight: .semibold))
                    Spacer()
                } else {
                    LauncherSearchField(text: $model.query, move: model.move, submit: submit,
                                        cancel: cancel, cycle: model.cycleCategory,
                                        moveHorizontally: model.moveApplicationHorizontally,
                                        invalidatePreviewSelection: model.clearPreviewKeyboardSelection)
                        .frame(height: 36)
                }
                if model.modules.isEnabled(.windowManagement) {
                    Button(action: openWindowLayouts) {
                        Image(systemName: "rectangle.split.2x1").frame(width: 30, height: 32)
                    }
                    .buttonStyle(LauncherToolbarButtonStyle())
                    .help("Окна и раскладки")
                    .accessibilityLabel("Окна и раскладки")
                    Button(action: openWorkspaces) {
                        Image(systemName: "square.grid.2x2").frame(width: 30, height: 32)
                    }
                    .buttonStyle(LauncherToolbarButtonStyle())
                    .help("Рабочие пространства")
                    .accessibilityLabel("Рабочие пространства")
                }
                if model.modules.isEnabled(.textRecognition) {
                    Button(action: captureScreenText) {
                        Image(systemName: "text.viewfinder").frame(width: 30, height: 32)
                    }
                    .buttonStyle(LauncherToolbarButtonStyle())
                    .help("Текст с экрана")
                    .accessibilityLabel("Текст с экрана")
                }
                Button(action: openMirror) {
                    Image(systemName: "web.camera").frame(width: 30, height: 32)
                }
                .buttonStyle(LauncherToolbarButtonStyle())
                .help("Зеркало (вебкамера)")
                .accessibilityLabel("Зеркало")
                Button(action: openSettings) {
                    Image(systemName: "slider.horizontal.3").frame(width: 32, height: 32)
                }
                .buttonStyle(LauncherToolbarButtonStyle())
                .help("Настройки Launcher")
                .accessibilityLabel("Настройки Launcher")
            }
            .frame(height: 36)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack(spacing: 6) {
                ForEach(model.availableCategories) { category in
                    let isSelected = model.category == category
                    Button { model.category = category } label: {
                        Text(category.title)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .padding(.horizontal, 12)
                            .frame(height: 26)
                            .background(
                                isSelected ? ObsidianTheme.mintSurface : Color.white.opacity(0.05),
                                in: Capsule()
                            )
                            .overlay {
                                Capsule().strokeBorder(
                                    isSelected ? ObsidianTheme.mintBorder : Color.white.opacity(0.08),
                                    lineWidth: 0.8
                                )
                            }
                            .foregroundStyle(isSelected ? ObsidianTheme.mint : ObsidianTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .help("\(category.title) — \(category.keyboardShortcutHint)")
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
                Spacer()
                if isCompactEmpty {
                    HStack(spacing: 5) {
                        ObsidianKeycap(text: "Tab")
                        Text("Фильтр")
                            .font(.system(size: 10.5))
                            .foregroundStyle(ObsidianTheme.textMuted)
                    }
                } else if model.modules.isEnabled(.networkTools) {
                    Button(action: openSpeedTest) {
                        Label("Speedtest", systemImage: "speedometer")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .background(ObsidianTheme.mintSurface, in: Capsule())
                            .overlay { Capsule().strokeBorder(ObsidianTheme.mintBorder, lineWidth: 0.8) }
                            .foregroundStyle(ObsidianTheme.mint)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .help("Проверить скорость интернета до Москвы и Франкфурта")
                    .accessibilityLabel("Speedtest — проверка скорости интернета")
                }
            }
            .frame(height: 26)
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
        .frame(height: Self.compactHeight, alignment: .top)
    }

    private var expandedBody: some View {
        VStack(spacing: 0) {
            ObsidianDivider(axis: .horizontal)

            if model.category == .ai {
                AIChatView(store: model.aiChat, selection: model.textSelection, close: close, cycle: model.cycleCategory,
                           focusComposer: focusInput, openSettings: openSettings,
                           requestSelectionAccess: requestSelectionAccess, pasteResponse: pasteAIResponse,
                           chooseAttachments: chooseAttachments)
            } else if model.actionResult != nil {
                LauncherActionsView(model: model, perform: performAction)
            } else if let destination = model.jiraActionDestination, let source = model.actionSource {
                LauncherJiraActionView(source: source, destination: destination) {
                    guard model.jiraActionDestination?.id == destination.id else { return }
                    model.jiraActionDestination = nil
                    focusInput()
                }.id(destination.id)
            } else if model.showsQuickAI {
                LauncherQuickAIView(model: model, store: model.aiChat, openSettings: openSettings)
            } else if let event = model.selectedNoolEvent {
                LauncherMeetingDetail(event: event, back: { model.selectedNoolEvent = nil },
                                      join: model.joinSelectedMeeting)
            } else {
                VStack(spacing: 0) {
                    if model.category == .all || model.category == .applications {
                        LauncherApplicationLayoutPicker(settings: model.settings, focusInput: focusInput)
                    }
                    if model.results.isEmpty {
                        emptyState.frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        LauncherResultsView(model: model, settings: model.settings,
                                            activate: activate, performAction: performAction)
                    }
                }
            }

            if model.category != .ai, !model.showsQuickAI, let message = model.message ?? model.sourceError {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ObsidianTheme.mint.opacity(0.9))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.vertical, 6)
                    .accessibilityLabel(message)
            }

            if model.category != .ai {
                ObsidianDivider(axis: .horizontal)
                LauncherFooterBar(model: model, activate: activate, focusInput: focusInput)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func submit(_ paste: Bool) {
        if let result = model.actionResult {
            let actions = model.resultActions(for: result)
            if actions.indices.contains(model.selectedActionIndex) { performAction(actions[model.selectedActionIndex], result) }
            return
        }
        guard model.jiraActionDestination == nil else { return }
        guard model.selectedNoolEvent == nil, !model.showsQuickAI else { return }
        if let result = model.selectedResult { activate(result, paste) }
    }

    private func cancel() {
        if model.actionResult != nil { model.closeActions() }
        else if model.jiraActionDestination != nil { model.jiraActionDestination = nil }
        else if model.showsQuickAI { model.closeQuickAI() }
        else if model.selectedNoolEvent != nil { model.selectedNoolEvent = nil }
        else { close() }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: model.category == .clipboard ? "clipboard" : "magnifyingglass")
                .font(.system(size: 32, weight: .ultraLight)).foregroundStyle(NotchPalette.secondary)
            Text(emptyTitle).font(.system(size: 15, weight: .medium))
            Text(emptyDetail).font(.system(size: 12)).foregroundStyle(NotchPalette.secondary)
                .multilineTextAlignment(.center).frame(maxWidth: 400)
            if model.category == .clipboard && !model.settings.clipboardEnabled {
                Button("Настроить историю буфера", action: openSettings)
                    .buttonStyle(.bordered).tint(NotchPalette.accent)
            }
        }.padding(24)
    }

    private var emptyTitle: String {
        if model.category == .clipboard && !model.settings.clipboardEnabled && model.snippets.items.isEmpty { return "История буфера выключена" }
        if model.isSearching { return "Ищем…" }
        if model.query.isEmpty { return model.category == .files ? "Найдите файл или папку" : "Здесь пока пусто" }
        return "Ничего не найдено"
    }

    private var emptyDetail: String {
        if model.category == .clipboard { return "Здесь доступны сохранённые шаблоны и включённая история буфера. Шаблон можно сохранить через ⌘K." }
        if model.category == .files { return "Введите имя. Папки для поиска можно выбрать в настройках Launcher." }
        return "Начните вводить название приложения, файла, выражение (24 * 7) или любое слово для автоматического перевода и значения."
    }
}
