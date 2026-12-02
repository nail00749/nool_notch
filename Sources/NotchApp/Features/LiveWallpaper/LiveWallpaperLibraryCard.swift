import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LiveWallpaperLibraryCard: View {
    @ObservedObject var controller: LiveWallpaperController
    let target: LiveWallpaperTarget
    @State private var isDropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 10)]

    var body: some View {
        SettingsCard(title: "Библиотека", icon: "film.stack") {
            VStack(alignment: .leading, spacing: 12) {
                if controller.displays.count > 1, !controller.items.isEmpty {
                    Label("Для: \(targetTitle)", systemImage: "scope")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(NotchPalette.accent)
                }
                sectionTitle("Интерактивные сцены")
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(LiveWallpaperItem.presets) { item in tile(item) }
                }
                sectionTitle("Мои обои")
                if controller.fileItems.isEmpty {
                    emptyLibrary
                } else {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(controller.fileItems) { item in tile(item) }
                    }
                }
                HStack(spacing: 8) {
                    Button(controller.isImporting ? "Добавляется…" : "Добавить файлы…", action: chooseVideos)
                        .buttonStyle(.bordered)
                        .disabled(controller.isImporting)
                    Button("Открыть папку", action: controller.revealFolder)
                        .buttonStyle(.bordered)
                    Button("Обновить", action: controller.reloadLibrary)
                        .buttonStyle(.plain).foregroundStyle(NotchPalette.accent)
                }
                .frame(minHeight: 40)
                Button("Импорт Wallpaper Engine…", action: chooseWallpaperEngine)
                    .buttonStyle(.bordered)
                    .disabled(controller.isImporting)
                Text("Wallpaper Engine: выберите scene.pkg или папку проекта. Экспериментальная поддержка сцен, анимаций и эффектов. SceneScript, звук и реакция на системное аудио пока не поддерживаются; некоторые эффекты могут отличаться.")
                    .settingsHintStyle()
                Text("Видео MP4, MOV, M4V и картинки JPEG, PNG, HEIC копируются в локальную папку NooL. Картинка становится сценой с параллаксом и частицами. Файлы можно перетащить сюда.")
                    .settingsHintStyle()
            }
            .padding(4)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(NotchPalette.accent, style: StrokeStyle(lineWidth: 2, dash: [6]))
                    .opacity(isDropTargeted ? 1 : 0)
            }
            .dropDestination(for: URL.self) { urls, _ in
                controller.importVideos(urls)
                return !urls.isEmpty
            } isTargeted: { isDropTargeted = $0 }
        }
    }

    private var targetTitle: String {
        switch target {
        case .allDisplays: "все экраны"
        case .display(let key): controller.displays.first { $0.key == key }?.name ?? "экран"
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(NotchPalette.secondary)
            .padding(.top, 2)
    }

    private var emptyLibrary: some View {
        VStack(spacing: 8) {
            Image(systemName: "film")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(NotchPalette.secondary)
            Text("Пока нет видео")
                .font(.system(size: 12, weight: .semibold))
            Text("Перетащите сюда видео или картинку")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(NotchPalette.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }

    private func tile(_ item: LiveWallpaperItem) -> some View {
        let isSelected = controller.fileName(for: target) == item.fileName
        return Button { controller.assign(item, to: target) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color.clear
                    .aspectRatio(16 / 10, contentMode: .fit)
                    .overlay {
                        LiveWallpaperPosterView(controller: controller, fileName: item.fileName, cornerRadius: 10)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? NotchPalette.accent : NotchPalette.separator,
                                          lineWidth: isSelected ? 2.5 : 1)
                    }
                    .overlay(alignment: .bottomLeading) {
                        if case .image = item.content {
                            Label("Сцена", systemImage: "sparkles")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 3)
                                .background(.black.opacity(0.55), in: Capsule())
                                .padding(6)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white, NotchPalette.accent)
                                .padding(6)
                        }
                    }
                Text(item.title)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(isSelected ? NotchPalette.text : NotchPalette.secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            Button("На все экраны") { controller.assign(item, to: .allDisplays) }
            ForEach(controller.displays.count > 1 ? controller.displays : []) { display in
                Button("Только на «\(display.name)»") { controller.assign(item, to: .display(display.key)) }
            }
            if item.url != nil {
                Button("Показать в Finder") { controller.reveal(item) }
                Divider()
                Button("Переместить в Корзину", role: .destructive) { controller.remove(item) }
            }
        }
    }

    private func chooseVideos() {
        let panel = NSOpenPanel()
        panel.title = "Выберите видео или картинки для обоев"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie, UTType("com.apple.m4v-video") ?? .movie,
                                     .jpeg, .png, .heic]
        guard panel.runModal() == .OK else { return }
        controller.importVideos(panel.urls)
    }

    private func chooseWallpaperEngine() {
        let panel = NSOpenPanel()
        panel.title = "Импорт сцены Wallpaper Engine"
        panel.message = "Выберите scene.pkg, project.json или папку проекта. ZIP-архив сначала распакуйте в Finder."
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.folder, .json, UTType(filenameExtension: "pkg") ?? .data]
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK else { return }
        controller.importVideos(panel.urls)
    }
}
