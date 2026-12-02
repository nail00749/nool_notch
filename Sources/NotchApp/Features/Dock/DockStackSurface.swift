import AppKit
import QuickLookThumbnailing
import SwiftUI

struct DockStackSurface: View {
    @ObservedObject var provider: DockFileStackProvider
    @ObservedObject var preferences: DockPreferences
    let element: DockElement
    let interactionChanged: (Bool) -> Void
    /// Built-in stacks (Downloads) keep their order in preferences instead of element options.
    var sortOverride: Binding<DockStackSort>? = nil
    var styleOverride: Binding<DockStackStyle>? = nil
    /// Subfolders opened inside the stack, like browsing in Finder; the root is the stack folder.
    @State private var trail: [URL] = []
    @State private var selection: String?
    @StateObject private var thumbnails = DockThumbnailLoader()

    private var options: [String: String] {
        preferences.items.first { $0.id == element.id }?.options ?? element.options
    }
    private var sort: DockStackSort {
        if let sortOverride { return sortOverride.wrappedValue }
        return DockStackSort(rawValue: options["sort"] ?? "") ?? .modified
    }
    private var style: DockStackStyle {
        if let styleOverride { return styleOverride.wrappedValue }
        return DockStackStyle(rawValue: options["style"] ?? "") ?? .automatic
    }
    private var resolvedStyle: DockStackStyle {
        let resolved = style.resolved(itemCount: provider.items.count + (provider.hasMore ? 1 : 0),
                                      position: preferences.position)
        // The fan lives in its own transparent window; inside this panel it becomes icons.
        return resolved == .fan ? .grid : resolved
    }
    private var root: URL? { element.directoryPath.map { URL(fileURLWithPath: $0, isDirectory: true) } }
    private var current: URL? { trail.last ?? root }

    var body: some View {
        panel.preferredColorScheme(.dark)
            .task(id: "\(sort.rawValue)|\(current?.path ?? "")") {
                if let current { await provider.load(directory: current, sort: sort) }
            }
            .onAppear { interactionChanged(true) }
            .onDisappear { provider.cancel(); thumbnails.cancel(); interactionChanged(false) }
    }

    private var panelWidth: CGFloat {
        switch resolvedStyle {
        case .list: 340
        case .columns: 600
        case .gallery: 460
        default: 390
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if provider.isLoading, resolvedStyle != .columns { ProgressView().controlSize(.small) }
            if let error = provider.errorMessage, resolvedStyle != .columns {
                Text(error).foregroundStyle(.orange).font(.caption)
            }
            switch resolvedStyle {
            case .columns:
                if let current {
                    DockStackColumns(provider: provider, root: current, sort: sort).id("\(current.path)|\(sort.rawValue)")
                }
            case .gallery: gallery
            case .list: ScrollView { list }.frame(maxHeight: 360)
            default: ScrollView { icons }.frame(maxHeight: 360)
            }
            if provider.items.isEmpty, !provider.isLoading, provider.errorMessage == nil, resolvedStyle != .columns {
                Text("Папка пуста").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 80)
            }
            Button("Открыть в Finder", action: openInFinder).controlSize(.small)
        }.padding(16).frame(width: panelWidth)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if !trail.isEmpty {
                Button { trail.removeLast(); selection = nil } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).help("Назад").accessibilityLabel("Назад")
            }
            Text(trail.last?.lastPathComponent ?? element.title).font(.headline).lineLimit(1)
            Spacer()
            Picker("Порядок", selection: Binding(get: { sort }, set: { value in
                if let sortOverride { sortOverride.wrappedValue = value }
                else { preferences.setOption("sort", value: value.rawValue, for: element.id) }
            })) {
                ForEach(DockStackSort.allCases) { Text($0.title).tag($0) }
            }.labelsHidden().pickerStyle(.menu).frame(width: 150)
            Picker("Вид", selection: Binding(get: { style }, set: { value in
                if let styleOverride { styleOverride.wrappedValue = value }
                else { preferences.setOption("style", value: value.rawValue, for: element.id) }
            })) {
                ForEach(DockStackStyle.allCases) { Text($0.title).tag($0) }
            }.labelsHidden().pickerStyle(.menu).frame(width: 118)
        }
    }

    /// Folders open in place (like a Finder window); files and bundles open in their app.
    private func activate(_ file: DockStackFile) {
        if file.isBrowsable { trail.append(file.url); selection = nil }
        else { provider.open(file) }
    }

    private var list: some View {
        LazyVStack(spacing: 2) {
            ForEach(provider.items) { file in
                HStack(spacing: 10) {
                    Image(nsImage: provider.icon(for: file)).resizable().frame(width: 32, height: 32)
                    Text(file.title).font(.system(size: 12)).lineLimit(1)
                    Spacer()
                    if let date = file.modifiedAt {
                        Text(date, format: .dateTime.day().month(.abbreviated).hour().minute())
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    if file.isBrowsable { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
                }.padding(6)
                    .dockTapTarget(file.title) { activate(file) }
                    .modifier(DockStackFileActions(provider: provider, file: file))
            }
            more
        }
    }

    private var icons: some View {
        VStack(spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 8), count: 4), spacing: 12) {
                ForEach(provider.items) { file in
                    VStack(spacing: 5) {
                        Image(nsImage: provider.icon(for: file)).resizable().frame(width: 52, height: 52)
                        Text(file.title).font(.system(size: 10)).lineLimit(2)
                            .multilineTextAlignment(.center).frame(height: 26, alignment: .top)
                    }.frame(width: 84).padding(.vertical, 4)
                        .dockTapTarget(file.title) { activate(file) }
                        .modifier(DockStackFileActions(provider: provider, file: file))
                }
            }.padding(.vertical, 4)
            more
        }
    }

    /// Finder gallery: a large Quick Look thumbnail of the selection above a filmstrip.
    private var gallery: some View {
        let selected = provider.items.first { $0.id == selection } ?? provider.items.first
        return VStack(spacing: 10) {
            if let selected {
                VStack(spacing: 6) {
                    Group {
                        if let image = thumbnails.image(for: selected.url) {
                            Image(nsImage: image).resizable().scaledToFit()
                        } else {
                            Image(nsImage: provider.icon(for: selected)).resizable().scaledToFit().padding(40)
                        }
                    }.frame(width: 428, height: 220)
                        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                        .onTapGesture(count: 2) { activate(selected) }
                    Text(selected.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    if let date = selected.modifiedAt {
                        Text(date, format: .dateTime.day().month(.wide).year().hour().minute())
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }.task(id: selected.id) { await thumbnails.load(selected.url, size: CGSize(width: 428, height: 220)) }
                    .modifier(DockStackFileActions(provider: provider, file: selected))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(provider.items) { file in
                        Image(nsImage: provider.icon(for: file)).resizable().frame(width: 44, height: 44)
                            .padding(4)
                            .background(file.id == selected?.id ? ObsidianTheme.mintSurface : .clear,
                                        in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { activate(file) }
                            .onTapGesture { selection = file.id }
                            .help(file.title)
                            .modifier(DockStackFileActions(provider: provider, file: file))
                    }
                    if provider.hasMore { Button("Ещё") { Task { await provider.loadMore() } } }
                }.padding(.horizontal, 2)
            }.frame(height: 56)
        }
    }

    @ViewBuilder private var more: some View {
        if provider.hasMore { Button("Показать ещё") { Task { await provider.loadMore() } }.padding(8) }
    }

    private func openInFinder() {
        if let current { NSWorkspace.shared.open(current) }
    }
}

/// Finder column view: each selected folder opens the next column to the right.
private struct DockStackColumns: View {
    let provider: DockFileStackProvider
    let root: URL
    let sort: DockStackSort
    @State private var columns: [Column] = []
    @State private var error: String?

    struct Column: Identifiable {
        let url: URL
        var files: [DockStackFile]
        var selected: String?
        var id: String { url.path }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error { Text(error).foregroundStyle(.orange).font(.caption) }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        ForEach(Array(columns.enumerated()), id: \.element.id) { index, column in
                            columnView(column, index: index)
                            Divider()
                        }
                    }
                }.onChange(of: columns.count) { _, _ in
                    if let last = columns.last { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(last.id, anchor: .trailing) } }
                }
            }.frame(height: 320)
                .background(.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
        }.task { await open(root, at: 0) }
    }

    private func columnView(_ column: Column, index: Int) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(column.files.prefix(1_000)) { file in
                    HStack(spacing: 7) {
                        Image(nsImage: provider.icon(for: file)).resizable().frame(width: 18, height: 18)
                        Text(file.title).font(.system(size: 12)).lineLimit(1)
                        Spacer(minLength: 2)
                        if file.isBrowsable { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 7).padding(.vertical, 4)
                        .background(column.selected == file.id ? ObsidianTheme.mintSurface : .clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { if !file.isBrowsable { provider.open(file) } }
                        .onTapGesture { select(file, in: index) }
                        .modifier(DockStackFileActions(provider: provider, file: file))
                }
            }.padding(4)
        }.frame(width: 190).id(column.id)
    }

    private func select(_ file: DockStackFile, in index: Int) {
        guard columns.indices.contains(index) else { return }
        columns[index].selected = file.id
        columns.removeSubrange((index + 1)...)
        if file.isBrowsable { Task { await open(file.url, at: index + 1) } }
    }

    private func open(_ url: URL, at index: Int) async {
        let sort = sort
        do {
            let files = try await Task.detached(priority: .userInitiated) {
                try DockFileStackProvider.read(directory: url, sort: sort)
            }.value
            guard !Task.isCancelled, columns.count >= index else { return }
            columns.removeSubrange(index...)
            columns.append(Column(url: url, files: files))
            error = nil
        } catch {
            if !(error is CancellationError) { self.error = "Не удалось прочитать папку: \(error.localizedDescription)" }
        }
    }
}

/// Quick Look thumbnails for the gallery; generated on demand and kept for a few files.
@MainActor
final class DockThumbnailLoader: ObservableObject {
    @Published private var images: [String: NSImage] = [:]
    private var order: [String] = []
    private var request: QLThumbnailGenerator.Request?

    func image(for url: URL) -> NSImage? { images[url.path] }

    func load(_ url: URL, size: CGSize) async {
        guard images[url.path] == nil else { return }
        cancel()
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let request = QLThumbnailGenerator.Request(fileAt: url, size: size, scale: scale, representationTypes: .thumbnail)
        self.request = request
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
              !Task.isCancelled else { return }
        images[url.path] = representation.nsImage
        order.append(url.path)
        if order.count > 24 { images.removeValue(forKey: order.removeFirst()) }
    }

    func cancel() {
        if let request { QLThumbnailGenerator.shared.cancel(request) }
        request = nil
    }
}

struct DockStackFileActions: ViewModifier {
    let provider: DockFileStackProvider
    let file: DockStackFile
    var onDragEnd: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                Button("Открыть") { provider.open(file) }
                Button("Быстрый просмотр") { provider.quickLook(file) }
                Button("Показать в Finder") { provider.reveal(file) }
            }
            .dockFileDrag(file.url, icon: { provider.icon(for: file) }, onEnd: onDragEnd)
    }
}
