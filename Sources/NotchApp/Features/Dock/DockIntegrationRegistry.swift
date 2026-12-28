import SwiftUI

/// Each built-in module owns its presentation; the strip only knows this catalog.
@MainActor
struct DockIntegration {
    let id: String
    let title: String
    let symbol: String
    let supportedSpans: [Int]
    let isAvailable: (NotchViewModel) -> Bool
    let content: (DockElement, DockIntegrationContext) -> AnyView
}

@MainActor
struct DockIntegrationContext {
    let model: NotchViewModel
    let preferences: DockPreferences
    let interactionChanged: (Bool) -> Void
    let openLauncher: () -> Void
    let openDisplays: () -> Void
    var popoverEdge: Edge = .top
    var surfaceGeneration: Int = 0
    var openSpeedTest: () -> Void = {}
    var openMacCleaner: () -> Void = {}
}

@MainActor
enum DockIntegrationRegistry {
    static let integrations: [DockIntegration] = [
        DockIntegration(id: "cooling", title: "Охлаждение", symbol: "fanblades", supportedSpans: [1, 2, 3],
                        isAvailable: { _ in true }) { element, context in
            AnyView(DockCoolingWidget(span: element.span, interactionChanged: context.interactionChanged,
                                      arrowEdge: context.popoverEdge, dismissalEpoch: context.surfaceGeneration))
        },
        DockIntegration(id: "speedtest", title: "Speedtest", symbol: "speedometer", supportedSpans: [1, 2, 3],
                        isAvailable: { $0.modules.isEnabled(.networkTools) }) { element, context in
            AnyView(DockSpeedTestWidget(span: element.span, interactionChanged: context.interactionChanged,
                                       arrowEdge: context.popoverEdge, dismissalEpoch: context.surfaceGeneration,
                                       openFullPanel: context.openSpeedTest))
        },
        DockIntegration(id: "macCleaner", title: "Очистка Mac", symbol: "bubbles.and.sparkles", supportedSpans: [1, 2],
                        isAvailable: { $0.modules.isEnabled(.macCleaner) }) { element, context in
            AnyView(DockMacCleanerWidget(span: element.span, openCleaner: context.openMacCleaner))
        },
        DockIntegration(id: "music", title: "Музыка", symbol: "music.note", supportedSpans: [1, 2, 3],
                        isAvailable: { $0.modules.isEnabled(.music) }) {
            AnyView(DockMusicWidget(model: $1.model, span: $0.span, interactionChanged: $1.interactionChanged))
        },
        DockIntegration(id: "calendar", title: "Календарь", symbol: "calendar", supportedSpans: [1, 2, 3],
                        isAvailable: { $0.modules.isEnabled(.calendar) }) {
            AnyView(DockCalendarWidget(model: $1.model, span: $0.span, interactionChanged: $1.interactionChanged,
                                       arrowEdge: $1.popoverEdge))
        },
        DockIntegration(id: "timer", title: "Таймер", symbol: "timer", supportedSpans: [1, 2],
                        isAvailable: { $0.modules.isEnabled(.liveActivities) }) {
            AnyView(DockTimerWidget(source: $1.model.timerSource, span: $0.span,
                                   interactionChanged: $1.interactionChanged, arrowEdge: $1.popoverEdge))
        },
        DockIntegration(id: "note", title: "Заметка", symbol: "note.text", supportedSpans: [1, 2, 3],
                        isAvailable: { _ in true }) {
            AnyView(DockNoteWidget(preferences: $1.preferences, span: $0.span,
                                  interactionChanged: $1.interactionChanged, arrowEdge: $1.popoverEdge))
        },
        DockIntegration(id: "batteries", title: "Заряд устройств", symbol: "battery.75percent",
                        supportedSpans: [1, 2, 3], isAvailable: { _ in true }) { element, _ in
            AnyView(DockBatteryWidget(span: element.span))
        },
        DockIntegration(id: "systemLoad", title: "Нагрузка", symbol: "cpu", supportedSpans: [1, 2, 3],
                        isAvailable: { _ in true }) { element, context in
            AnyView(DockSystemLoadWidget(span: element.span, interactionChanged: context.interactionChanged,
                                        arrowEdge: context.popoverEdge, dismissalEpoch: context.surfaceGeneration))
        },
        DockIntegration(id: "quotas", title: "Лимиты AI", symbol: "gauge.with.dots.needle.67percent",
                        supportedSpans: [1, 2, 3], isAvailable: { $0.modules.isEnabled(.quotas) }) {
            AnyView(DockQuotaWidget(model: $1.model, span: $0.span))
        },
        DockIntegration(id: "toggles", title: "Переключатели", symbol: "switch.2", supportedSpans: [1, 2, 3],
                        isAvailable: { _ in true }) {
            AnyView(DockTogglesWidget(model: $1.model, span: $0.span, interactionChanged: $1.interactionChanged))
        },
        DockIntegration(id: "homeAssistant", title: "Умный дом", symbol: "house.fill", supportedSpans: [1, 2, 3],
                        isAvailable: { $0.modules.isEnabled(.homeAssistant) }) { element, context in
            AnyView(DockHomeAssistantWidget(
                store: context.model.homeAssistant,
                span: element.span,
                interactionChanged: context.interactionChanged,
                arrowEdge: context.popoverEdge,
                dismissalEpoch: context.surfaceGeneration,
                onOpenNotchPanel: { context.model.openPanel(.homeAssistant) }
            ))
        },
        DockIntegration(id: "launcher", title: "Launcher", symbol: "magnifyingglass", supportedSpans: [1],
                        isAvailable: { _ in true }) { _, context in
            AnyView(DockActionWidget(symbol: "magnifyingglass", title: "Launcher", action: context.openLauncher))
        },
        DockIntegration(id: "displays", title: "Дисплеи", symbol: "display.2", supportedSpans: [1],
                        isAvailable: { $0.modules.isEnabled(.displays) }) { _, context in
            AnyView(DockActionWidget(symbol: "display.2", title: "Дисплеи", action: context.openDisplays))
        }
    ]

    static func integration(_ id: String?) -> DockIntegration? {
        integrations.first { $0.id == id }
    }
}
