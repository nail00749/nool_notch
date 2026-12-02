import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DockFolderSurface<Content: View>: View {
    @ObservedObject var preferences: DockPreferences
    let element: DockElement
    var isDropTargeted = false
    let interactionChanged: (Bool) -> Void
    @ViewBuilder var child: (DockElement) -> Content

    private var current: DockElement { preferences.items.first { $0.id == element.id } ?? element }
    private var gridHeight: CGFloat {
        let rows = max(1, (current.children.count + 3) / 4)
        return min(330, CGFloat(rows) * 83 + CGFloat(rows - 1) * 16 + 8)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("Название папки", text: Binding(get: { current.title }, set: {
                preferences.rename(id: element.id, title: $0)
            })).textFieldStyle(.plain).font(.system(size: 19, weight: .semibold)).accessibilityLabel("Название папки")
            if current.children.isEmpty {
                Text("Перетащите приложения в эту папку").foregroundStyle(.secondary).font(.system(size: 12))
            }
            if !current.children.isEmpty {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(72), spacing: 12), count: 4), spacing: 16) {
                        ForEach(current.children) { item in child(item) }
                    }.padding(.vertical, 4)
                }.frame(height: gridHeight)
            }
        }.padding(22).frame(width: 370)
            .overlay {
                RoundedRectangle(cornerRadius: 14).strokeBorder(ObsidianTheme.mint.opacity(isDropTargeted ? 0.55 : 0), lineWidth: 1.5)
                    .padding(6).allowsHitTesting(false)
            }
            .animation(.easeOut(duration: 0.15), value: isDropTargeted)
            .contentShape(Rectangle())
            .preferredColorScheme(.dark)
            .onAppear { interactionChanged(true) }.onDisappear { interactionChanged(false) }
    }
}

struct DockCatalogView: View {
    @ObservedObject var preferences: DockPreferences
    @ObservedObject var applications: DockApplicationStore
    let interactionChanged: (Bool) -> Void
    @State private var query = ""
    @State private var error: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Добавить в Dock").font(.system(size: 16, weight: .semibold))
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Приложения, виджеты и действия", text: $query).textFieldStyle(.plain).focused($searchFocused)
            }.padding(10).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(DockIntegrationRegistry.integrations.filter { matches($0.title) }, id: \.id) { entry in
                        row(title: entry.title, symbol: entry.symbol,
                            added: preferences.items.contains { $0.integrationID == entry.id }) {
                            _ = preferences.addIntegration(entry.id)
                        }
                    }
                    Divider().padding(.vertical, 7)
                    if applications.isCatalogLoading {
                        HStack(spacing: 9) {
                            ProgressView().controlSize(.small)
                            Text("Загрузка приложений…").foregroundStyle(.secondary)
                        }.padding(8)
                    }
                    ForEach(applications.catalog.filter { matches($0.title) }) { app in
                        Button { _ = preferences.addApplication(URL(fileURLWithPath: app.path)) } label: {
                            HStack(spacing: 11) {
                                Image(nsImage: applications.icon(for: app.path)).resizable().frame(width: 28, height: 28)
                                Text(app.title).frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: preferences.flattenedApps.contains { $0.applicationPath == app.path } ? "checkmark" : "plus")
                                    .foregroundStyle(.secondary)
                            }.padding(8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .disabled(preferences.flattenedApps.contains { $0.applicationPath == app.path })
                    }
                    if !query.isEmpty, !applications.isCatalogLoading,
                       applications.catalog.allSatisfy({ !matches($0.title) }),
                       DockIntegrationRegistry.integrations.allSatisfy({ !matches($0.title) }) {
                        Text("Ничего не найдено").foregroundStyle(.secondary).padding(14)
                    }
                }
            }.frame(maxHeight: 300)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("Приложение…") { choose(directory: false) }
                Button("Файловый стэк…") { choose(directory: true) }
                Spacer()
                Button { _ = preferences.addFolder(name: "Новая папка") } label: { Image(systemName: "folder.badge.plus") }
                    .help("Создать папку приложений")
            }.controlSize(.small)
        }.font(.system(size: 12)).padding(18).frame(width: 350).preferredColorScheme(.dark)
            .task { await applications.loadCatalog() }
            .onAppear { interactionChanged(true); searchFocused = true }
            .onDisappear { interactionChanged(false) }
    }

    private func matches(_ title: String) -> Bool { query.isEmpty || title.localizedCaseInsensitiveContains(query) }

    private func row(title: String, symbol: String, added: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol).font(.system(size: 18)).frame(width: 28, height: 28)
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: added ? "checkmark" : "plus").foregroundStyle(.secondary)
            }.padding(8).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(added)
    }

    private func choose(directory: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        if !directory { panel.allowedContentTypes = [.applicationBundle] }
        panel.allowsMultipleSelection = true
        panel.prompt = "Добавить"
        panel.begin { result in
            guard result == .OK else { return }
            Task { @MainActor in
                var success = true
                for url in panel.urls {
                    let added = directory ? preferences.addStack(url) : preferences.addApplication(url)
                    success = added && success
                }
                error = success ? nil : "Некоторые элементы уже добавлены или недоступны."
            }
        }
    }
}
