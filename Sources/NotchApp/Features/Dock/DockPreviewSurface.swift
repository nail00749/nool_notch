import AppKit
import SwiftUI

struct DockPreviewSurface: View {
    @ObservedObject var service: DockWindowPreviewService
    @Environment(\.dismiss) private var dismiss
    let applicationPath: String
    let title: String
    let interactionChanged: (Bool) -> Void
    var hoverChanged: (Bool) -> Void = { _ in }

    @State private var presentationID = UUID()
    /// Fixed for the whole presentation: a SwiftUI popover attached to a non-activating
    /// panel loses its anchor if its content resizes while snapshots load.
    @State private var layout: Layout

    struct Layout: Equatable {
        var width: CGFloat
        var thumbnailHeight: CGFloat
        var hints: Int
        static let empty = Layout(width: 220, thumbnailHeight: 0, hints: 0)
        var contentHeight: CGFloat {
            (thumbnailHeight > 0 ? thumbnailHeight + 24 : 44) + CGFloat(hints) * 16
        }
    }

    init(service: DockWindowPreviewService, applicationPath: String, title: String,
         interactionChanged: @escaping (Bool) -> Void, hoverChanged: @escaping (Bool) -> Void = { _ in }) {
        self.service = service
        self.applicationPath = applicationPath
        self.title = title
        self.interactionChanged = interactionChanged
        self.hoverChanged = hoverChanged
        let frames = Self.visibleWindowFrames(applicationPath: applicationPath)
        let hints = (service.hasCaptureAccess ? 0 : 1) + (service.hasAccessibilityAccess ? 0 : 1)
        _layout = State(initialValue: Self.layout(frames: frames, hints: hints))
    }

    /// Sized from the application's on-screen windows before anything loads; cheap WindowServer metadata only.
    static func layout(frames: [CGRect], hints: Int) -> Layout {
        let sizes = frames.prefix(6).map { thumbnailSize(image: nil, frame: $0) }
        guard !sizes.isEmpty else {
            return Layout(width: maxThumbnail.width, thumbnailHeight: maxThumbnail.height * 0.76, hints: hints)
        }
        let row = sizes.reduce(0) { $0 + $1.width } + CGFloat(sizes.count - 1) * 10
        return Layout(width: min(row, 640), thumbnailHeight: sizes.map(\.height).max() ?? 0, hints: hints)
    }

    /// `init` runs on every parent update while `@State` keeps the first value, so the
    /// WindowServer query is memoized briefly per application.
    private static var frameCache: (path: String, date: Date, frames: [CGRect])?

    private static func visibleWindowFrames(applicationPath: String) -> [CGRect] {
        if let cache = frameCache, cache.path == applicationPath, Date().timeIntervalSince(cache.date) < 1 {
            return cache.frames
        }
        let frames = queryWindowFrames(applicationPath: applicationPath)
        frameCache = (applicationPath, Date(), frames)
        return frames
    }

    private static func queryWindowFrames(applicationPath: String) -> [CGRect] {
        let pids = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath().path == applicationPath
        }.map(\.processIdentifier)
        return pids.flatMap(DockWindowServerMetadata.windows(for:)).filter {
            $0.isOnScreen && $0.alpha > 0 && $0.frame.width >= 80 && $0.frame.height >= 60
        }.map(\.frame)
    }

    private var ownsPresentation: Bool { service.isPresented(by: presentationID) }
    private var loading: Bool { !ownsPresentation || service.isLoading }
    private var emptyMessage: String {
        if loading { return "Загрузка окон…" }
        if !service.hasCaptureAccess && !service.hasAccessibilityAccess { return "Нужен доступ к окнам" }
        if service.errorMessage != nil { return "Не удалось загрузить окна" }
        return "Нет доступных окон"
    }

    private var windows: [DockWindowPreview] {
        service.isPresented(by: presentationID) ? service.windows : []
    }

    /// Thumbnails keep the window's aspect ratio inside a bounded box; the popover
    /// hugs them instead of reserving a fixed frame.
    static let maxThumbnail = CGSize(width: 260, height: 170)

    static func thumbnailSize(image: CGSize?, frame: CGRect) -> CGSize {
        let source = image.flatMap { $0.width > 1 && $0.height > 1 ? $0 : nil } ?? frame.size
        guard source.width > 1, source.height > 1 else { return CGSize(width: 206, height: 130) }
        let scale = min(maxThumbnail.width / source.width, maxThumbnail.height / source.height)
        return CGSize(width: max(96, (source.width * scale).rounded()), height: max(60, (source.height * scale).rounded()))
    }

    /// Window frames decide the card; a late snapshot only fills it. Never taller than the frozen row.
    private func size(of window: DockWindowPreview) -> CGSize {
        let natural = Self.thumbnailSize(image: nil, frame: window.frame)
        guard layout.thumbnailHeight > 0, natural.height > layout.thumbnailHeight else { return natural }
        let scale = layout.thumbnailHeight / natural.height
        return CGSize(width: (natural.width * scale).rounded(), height: layout.thumbnailHeight)
    }

    private var hints: [String] {
        guard layout.hints > 0 else { return [] }
        var result: [String] = []
        if !service.hasCaptureAccess { result.append("Для миниатюр разрешите запись экрана в настройках.") }
        if !service.hasAccessibilityAccess { result.append("Для выбора окна разрешите Универсальный доступ в настройках.") }
        return Array(result.prefix(layout.hints))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if windows.isEmpty {
                VStack(spacing: 6) {
                    if loading { ProgressView().controlSize(.small) }
                    Text(ownsPresentation ? service.errorMessage ?? emptyMessage : emptyMessage)
                        .font(.system(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(width: layout.width, height: layout.contentHeight - CGFloat(layout.hints) * 16)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(windows) { window in card(window, size: size(of: window)) }
                    }
                }.frame(width: layout.width, height: layout.contentHeight - CGFloat(layout.hints) * 16, alignment: .topLeading)
            }
            ForEach(hints, id: \.self) { hint in
                Text(hint).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: layout.width, height: 16, alignment: .leading)
            }
        }.padding(8)
            .frame(width: layout.width + 16, height: layout.contentHeight + 16, alignment: .topLeading)
            .overlay(alignment: .topTrailing) {
                if loading, !windows.isEmpty { ProgressView().controlSize(.mini).padding(12) }
            }
            .preferredColorScheme(.dark)
            .onHover(perform: hoverChanged)
            .accessibilityLabel(title)
            .task(id: applicationPath) {
                await service.show(applicationPath: applicationPath, presentationID: presentationID)
            }
            .onAppear { interactionChanged(true) }
            .onDisappear { service.cancel(presentationID: presentationID); interactionChanged(false) }
    }

    private func card(_ window: DockWindowPreview, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { perform(.activate, on: window) } label: {
                ZStack {
                    if let image = window.image {
                        Image(nsImage: image).resizable().scaledToFit()
                    } else {
                        RoundedRectangle(cornerRadius: 6).fill(.white.opacity(0.06))
                        VStack(spacing: 6) {
                            Image(systemName: window.isMinimized ? "minus.rectangle" : "macwindow")
                            Text(window.isMinimized ? "Свёрнуто" : "Без снимка").font(.caption)
                        }.foregroundStyle(.secondary)
                    }
                }.frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.12), lineWidth: 0.6) }
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("Открыть \(window.title)")
                .disabled(!window.availableActions.contains(.activate))
            HStack(spacing: 4) {
                Text(window.title).font(.system(size: 11)).lineLimit(1)
                Spacer(minLength: 2)
                Menu {
                    action("Перейти к окну", .activate, window)
                    action("Свернуть", .minimize, window)
                    action("Развернуть", .zoom, window)
                    Divider()
                    action("Левая половина", .leftHalf, window)
                    action("Правая половина", .rightHalf, window)
                    action("На следующий дисплей", .nextDisplay, window)
                    Divider()
                    action("Закрыть окно", .close, window)
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).fixedSize().help("Действия с окном")
            }.frame(width: size.width, height: 18)
        }
    }

    private func action(_ title: String, _ action: DockWindowAction, _ window: DockWindowPreview) -> some View {
        Button(title) { perform(action, on: window) }
            .disabled(!window.availableActions.contains(action))
    }

    private func perform(_ action: DockWindowAction, on window: DockWindowPreview) {
        Task { @MainActor in
            await service.perform(action, on: window, presentationID: presentationID)
            if action == .activate, service.errorMessage == nil, service.windows.isEmpty { dismiss() }
        }
    }
}
