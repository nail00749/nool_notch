import AppKit
import SwiftUI

enum DockSystemToggle: String, CaseIterable, Identifiable {
    case wifi, sound, darkMode, keepAwake, bluetooth
    var id: Self { self }

    var title: String {
        switch self {
        case .wifi: "Wi‑Fi"
        case .sound: "Звук"
        case .darkMode: "Тёмная тема"
        case .keepAwake: "Не засыпать"
        case .bluetooth: "Bluetooth"
        }
    }

    /// The closed tile previews these, like a folder icon previews its apps.
    static let preview: [DockSystemToggle] = [.wifi, .sound, .darkMode, .keepAwake]
    /// Tiles of the opened panel; sound gets its own slider row below them.
    static let panelTiles: [DockSystemToggle] = [.wifi, .bluetooth, .darkMode, .keepAwake]
}

/// Closed: a folder-like preview of the main toggles. A click opens a panel
/// with full controls; scrolling over the tile still changes the volume.
struct DockTogglesWidget: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var store: SystemTogglesStore
    @ObservedObject var appearance: DisplaySystemSettingsModel
    @ObservedObject var keepAwake: DisplayKeepAwakeModel
    let span: Int
    let interactionChanged: (Bool) -> Void
    @State private var showsPanel = false

    init(model: NotchViewModel, span: Int, store: SystemTogglesStore = .shared,
         interactionChanged: @escaping (Bool) -> Void = { _ in }) {
        self.model = model
        self.span = span
        self.store = store
        self.interactionChanged = interactionChanged
        appearance = model.displays.systemSettings
        keepAwake = model.displays.keepAwake
    }

    private var controls: DockToggleControls {
        DockToggleControls(store: store, appearance: appearance, keepAwake: keepAwake,
                           displaysEnabled: model.modules.isEnabled(.displays))
    }

    var body: some View {
        HStack(spacing: 9) {
            preview.frame(width: 42, height: 42)
            if span > 1 {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Управление").font(.system(size: 11, weight: .semibold))
                    Text(summary).font(.system(size: 10)).foregroundStyle(.white.opacity(0.56))
                }.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, span > 1 ? 8 : 0).dockWidgetSurface()
        .dockTapTarget("Управление системой") { showsPanel.toggle() }
        .background(DockScrollWheelReader { delta in
            store.adjustVolume(by: delta > 0 ? -1 : 1)
        })
        .help("Щелчок: открыть управление\nПрокрутка: громкость")
        .onAppear { store.beginViewing() }
        .onDisappear { store.endViewing() }
        .dockPopover(isPresented: $showsPanel, arrowEdge: .top) {
            DockTogglesPanel(controls: controls)
                .onAppear { interactionChanged(true) }
                .onDisappear { interactionChanged(false) }
        }
    }

    private var preview: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            GridRow { miniIcon(.wifi); miniIcon(.sound) }
            GridRow { miniIcon(.darkMode); miniIcon(.keepAwake) }
        }
        .padding(3)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private func miniIcon(_ toggle: DockSystemToggle) -> some View {
        let state = controls.state(of: toggle)
        return ZStack {
            Circle().fill(state.isOn == true ? Color.accentColor : .white.opacity(0.12))
            Image(systemName: state.symbol).font(.system(size: 7.5, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(width: 16, height: 16)
        .opacity(state.isEnabled ? 1 : 0.4)
    }

    private var summary: String {
        var parts: [String] = []
        if let wifi = store.wifiOn { parts.append(wifi ? "Wi‑Fi" : "Wi‑Fi выкл.") }
        if let audio = store.audio {
            parts.append(audio.isMuted ? "без звука" : "звук \(Int((audio.volume * 100).rounded()))%")
        }
        return parts.isEmpty ? "Wi‑Fi, звук, тема" : parts.joined(separator: " · ")
    }
}

/// State and actions shared by the closed preview and the open panel.
struct DockToggleControls {
    let store: SystemTogglesStore
    let appearance: DisplaySystemSettingsModel
    let keepAwake: DisplayKeepAwakeModel
    let displaysEnabled: Bool

    struct State {
        let isOn: Bool?
        let isEnabled: Bool
        let symbol: String
        let status: String
    }

    @MainActor
    func state(of toggle: DockSystemToggle) -> State {
        switch toggle {
        case .wifi:
            let on = store.wifiOn
            return State(isOn: on, isEnabled: on != nil, symbol: on == false ? "wifi.slash" : "wifi",
                         status: on.map { $0 ? "Вкл." : "Выкл." } ?? "Нет Wi‑Fi")
        case .sound:
            let audio = store.audio
            let muted = audio?.isMuted ?? false
            let volume = audio?.volume ?? 0
            let symbol = muted || volume == 0 ? "speaker.slash.fill"
                : volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
            return State(isOn: audio.map { !$0.isMuted }, isEnabled: audio?.canMute == true, symbol: symbol,
                         status: audio.map { $0.isMuted ? "Без звука" : "\(Int(($0.volume * 100).rounded()))%" } ?? "Нет выхода")
        case .darkMode:
            let dark = displaysEnabled ? appearance.darkMode.value : nil
            return State(isOn: dark, isEnabled: dark != nil && !appearance.isBusy,
                         symbol: dark == true ? "moon.fill" : "sun.max.fill",
                         status: displaysEnabled ? (dark.map { $0 ? "Вкл." : "Выкл." } ?? "Проверяем…")
                                                 : "Модуль «Дисплеи» выключен")
        case .keepAwake:
            let active = keepAwake.isActive
            let until = keepAwake.expiresAt.map { "до " + $0.formatted(date: .omitted, time: .shortened) }
            return State(isOn: active, isEnabled: displaysEnabled,
                         symbol: active ? "cup.and.saucer.fill" : "cup.and.saucer",
                         status: displaysEnabled ? (active ? (until ?? "Вкл.") : "Выкл.") : "Модуль «Дисплеи» выключен")
        case .bluetooth:
            return State(isOn: nil, isEnabled: true, symbol: "dot.radiowaves.left.and.right", status: "Настройки")
        }
    }

    @MainActor
    func perform(_ toggle: DockSystemToggle) {
        switch toggle {
        case .wifi: store.toggleWiFi()
        case .sound: store.toggleMute()
        case .darkMode:
            guard let dark = appearance.darkMode.value else { return }
            Task { await appearance.setDarkMode(!dark) }
        case .keepAwake:
            if keepAwake.isActive { keepAwake.stop() } else { keepAwake.start(minutes: nil) }
        case .bluetooth:
            if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
