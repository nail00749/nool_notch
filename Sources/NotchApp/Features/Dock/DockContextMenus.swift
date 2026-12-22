import AppKit
import SwiftUI

extension DockStrip {
    @ViewBuilder var dockStripMenu: some View {
        Toggle("Автоскрытие Dock", isOn: Binding(
            get: { preferences.visibility == .autoHide },
            set: { preferences.visibility = $0 ? .autoHide : .always }
        ))
    }

    /// System Dock application menu: Options, window commands, and Quit (⌥ — Force Quit).
    @ViewBuilder func appMenu(path: String, pinnedID: String?) -> some View {
        let app = applications.running.first { $0.path == path }
        Menu("Параметры") {
            Toggle("Оставить в Dock", isOn: Binding(get: { pinnedID != nil }, set: { keep in
                if keep { _ = preferences.addApplication(URL(fileURLWithPath: path)) }
                else if let pinnedID { preferences.remove(id: pinnedID) }
            }))
            Toggle("Открывать при входе", isOn: Binding(get: { loginItems.contains(path) }, set: { _ in
                loginItems.toggle(path: path)
            }))
            Button("Показать в Finder") { applications.revealInFinder(path: path) }
            if let pinnedID, preferences.items.contains(where: { $0.id == pinnedID }) {
                Menu("Переместить в папку") {
                    ForEach(preferences.items.filter { $0.kind == .folder }) { folder in
                        Button(folder.title) { _ = preferences.moveIntoFolder(pinnedID, folderID: folder.id) }
                    }
                    Button("Новая папка") {
                        let id = preferences.addFolder(name: "Новая папка")
                        _ = preferences.moveIntoFolder(pinnedID, folderID: id)
                    }
                }
            }
        }
        Divider()
        if let app {
            Button("Показать все окна") { showAllWindows(for: path) }
            Button(app.isHidden ? "Показать" : "Скрыть") { applications.setHidden(!app.isHidden, path: path) }
            Divider()
            quitItems(path)
        } else {
            Button("Открыть") { applications.open(path: path) }
        }
    }

    @ViewBuilder func quitItems(_ path: String) -> some View {
        if #available(macOS 15.0, *) {
            Button("Завершить") { applications.terminate(path: path) }
                .modifierKeyAlternate(.option) {
                    Button("Завершить принудительно") { applications.forceTerminate(path: path) }
                }
        } else {
            Button("Завершить") { applications.terminate(path: path) }
            Button("Завершить принудительно") { applications.forceTerminate(path: path) }
        }
    }

    @ViewBuilder func stackMenu(sort: Binding<DockStackSort>, style: Binding<DockStackStyle>) -> some View {
        Menu("Сортировка") {
            ForEach(DockStackSort.allCases) { value in
                Toggle(value.title, isOn: Binding(get: { sort.wrappedValue == value }, set: { _ in sort.wrappedValue = value }))
            }
        }
        Menu("Вид") {
            ForEach(DockStackStyle.allCases) { value in
                Toggle(value.title, isOn: Binding(get: { style.wrappedValue == value }, set: { _ in style.wrappedValue = value }))
            }
        }
        Divider()
    }

    func stackBinding<Value: RawRepresentable>(_ key: String, item: DockElement, fallback: Value) -> Binding<Value>
        where Value.RawValue == String {
        Binding(get: {
            let options = preferences.items.first { $0.id == item.id }?.options ?? item.options
            return Value(rawValue: options[key] ?? "") ?? fallback
        }, set: { preferences.setOption(key, value: $0.rawValue, for: item.id) })
    }

    @ViewBuilder func itemMenu(_ item: DockElement) -> some View {
        if item.kind == .app, let path = item.applicationPath {
            appMenu(path: path, pinnedID: item.id)
        } else {
            if item.kind == .stack, let path = item.directoryPath {
                stackMenu(sort: stackBinding("sort", item: item, fallback: DockStackSort.modified),
                          style: stackBinding("style", item: item, fallback: DockStackStyle.automatic))
                Button("Открыть в Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
            }
            if item.integrationID == "music" { musicMenu }
            if item.kind == .integration, !vertical,
               let entry = DockIntegrationRegistry.integration(item.integrationID), entry.supportedSpans.count > 1 {
                Menu("Ширина") {
                    ForEach(entry.supportedSpans, id: \.self) { span in
                        Button("\(span) \(span == 1 ? "ячейка" : "ячейки")") { preferences.setSpan(span, for: item.id) }
                    }
                }
            }
            Button("Убрать из Dock") { preferences.remove(id: item.id) }
        }
        Divider()
        dockStripMenu
    }

    /// DockView does not observe playback, so the items carry no state that could go stale.
    @ViewBuilder var musicMenu: some View {
        Button("Воспроизвести / пауза", action: model.nowPlayingTogglePlayPause)
        Button("Следующий трек", action: model.nowPlayingNextTrack)
        Button("Предыдущий трек", action: model.nowPlayingPreviousTrack)
        if !model.homeAssistantMusic.enabledPlayers.isEmpty {
            Divider()
            Menu("Источник: \(model.homeAssistantMusic.activeTargetName)") {
                Button("Mac (локально)") { model.selectMusicTarget(.localMac) }
                Divider()
                ForEach(model.homeAssistantMusic.enabledPlayers) { player in
                    Button(player.friendlyName) {
                        model.selectMusicTarget(.homeAssistant(entityId: player.entityId))
                    }
                }
            }
            if !model.homeAssistantMusic.isUsingHomeAssistantTarget,
               let firstSpeaker = model.homeAssistantMusic.primaryHandoffPlayer {
                Button("Отправить трек на \(firstSpeaker.friendlyName)") {
                    model.handoffCurrentTrackToHomeAssistant(entityId: firstSpeaker.entityId)
                }
            }
        }
        Divider()
        Button("Открыть YouTube Music и воспроизвести", action: model.openAndPlayYouTubeMusic)
        if model.youTubeMusic.isControlEnabled {
            Button("Нравится в YouTube Music", action: model.likeYouTubeMusicTrack)
        }
        Divider()
        Button("Подробнее…") { NotificationCenter.default.post(name: DockMusicWidget.showDetails, object: nil) }
        Button("Обновить", action: model.refreshNowPlaying)
        Divider()
    }
}
