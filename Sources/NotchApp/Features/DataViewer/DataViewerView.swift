import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct DataViewerView: View {
    @ObservedObject var controller: DataViewerController
    @FocusState private var searchFieldFocused: Bool
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if controller.isSearchVisible {
                searchBar
            }
            if controller.isURLPromptVisible {
                urlBar
            }
            if let notice = controller.statusNotice {
                noticeBanner(notice)
            }
            Divider().opacity(0.25)
            contentCanvas
        }
        .frame(minWidth: 680, minHeight: 520)
        .background(NotchPalette.surface)
        .foregroundStyle(NotchPalette.text)
        .tint(NotchPalette.accent)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(NotchPalette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .background {
            Group {
                Button("") {
                    controller.isSearchVisible = true
                    searchFieldFocused = true
                }.keyboardShortcut("f", modifiers: .command)
                Button("") { controller.zoomIn() }.keyboardShortcut("+", modifiers: .command)
                Button("") { controller.zoomOut() }.keyboardShortcut("-", modifiers: .command)
                Button("") { controller.resetZoom() }.keyboardShortcut("0", modifiers: .command)
                Button("") { controller.openFileDialog() }.keyboardShortcut("o", modifiers: .command)
                Button("") { controller.pasteFromClipboard() }.keyboardShortcut("v", modifiers: [.command, .shift])
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Image(systemName: controller.isOpenAPI ? "network" : controller.format.badgeSymbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if case let .ready(summary) = controller.state {
                    Text(summary)
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(NotchPalette.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if controller.availableModes.count > 1 {
                Picker("Режим", selection: $controller.viewMode) {
                    ForEach(controller.availableModes) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: CGFloat(controller.availableModes.count) * 76)
            }

            if controller.viewMode == .tree || controller.viewMode == .swagger {
                HStack(spacing: 3) {
                    Button(action: controller.expandAll) {
                        Image(systemName: "arrow.down.left.and.arrow.up.right")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Развернуть всё")

                    Button(action: controller.collapseAll) {
                        Image(systemName: "arrow.up.right.and.arrow.down.left")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Свернуть всё")
                }
            }

            Button {
                controller.isSearchVisible.toggle()
                if controller.isSearchVisible { searchFieldFocused = true }
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(controller.isSearchVisible ? NotchPalette.accent : nil)
            .help("Поиск (⌘F)")

            Button(action: controller.copyFormatted) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Скопировать отформатированный текст")

            Button(action: controller.pasteFromClipboard) {
                Image(systemName: "doc.on.clipboard")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Загрузить из буфера обмена (⇧⌘V)")

            Button {
                controller.isURLPromptVisible.toggle()
            } label: {
                Image(systemName: "globe")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(controller.isURLPromptVisible ? NotchPalette.accent : nil)
            .help("Загрузить Swagger / JSON по URL")

            Button(action: controller.openFileDialog) {
                Image(systemName: "doc.badge.plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Открыть файл… (⌘O)")

            if controller.sourceURL != nil {
                Button(action: controller.revealInFinder) {
                    Image(systemName: "folder")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Показать в Finder")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(NotchPalette.raised.opacity(0.8))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
            TextField("Поиск по ключам, значениям, эндпоинтам…", text: $controller.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($searchFieldFocused)
                .onSubmit { controller.findNext() }
            if !controller.searchQuery.isEmpty {
                Text(controller.searchMatchCount > 0
                     ? "\(controller.currentMatchIndex) / \(controller.searchMatchCount)"
                     : "0")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(NotchPalette.secondary)
            }
            Button(action: controller.findPrevious) {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(controller.searchMatchCount == 0)

            Button(action: controller.findNext) {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(controller.searchMatchCount == 0)

            Button {
                controller.isSearchVisible = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(NotchPalette.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(NotchPalette.surface.opacity(0.95))
    }

    private var urlBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe")
                .font(.system(size: 11))
                .foregroundStyle(NotchPalette.secondary)
            TextField("https://petstore3.swagger.io/api/v3/openapi.json", text: $controller.urlPromptText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit {
                    controller.loadRemoteURL(controller.urlPromptText)
                }
            Button("Загрузить") {
                controller.loadRemoteURL(controller.urlPromptText)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.mini)
            .disabled(controller.urlPromptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button {
                controller.isURLPromptVisible = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(NotchPalette.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(NotchPalette.surface.opacity(0.95))
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.signalMint)
            Text(text)
                .font(.system(size: 11, weight: .medium))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color.signalMint.opacity(0.12))
    }

    private var contentCanvas: some View {
        ZStack {
            DataWebViewRepresentable(controller: controller)

            switch controller.state {
            case .loading:
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular).tint(NotchPalette.accent)
                    Text("Загружаю данные…")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(NotchPalette.secondary)
                }
                .padding(18)
                .background(NotchPalette.raised.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            case let .failed(message):
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(Color.signalAmber)
                    Text(message)
                        .font(.system(size: 12, weight: .medium))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 360)
                    HStack(spacing: 8) {
                        Button("Открыть файл…", action: controller.openFileDialog)
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        if controller.sourceURL != nil {
                            Button("Показать в Finder", action: controller.revealInFinder)
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
                .padding(20)
                .background(NotchPalette.raised.opacity(0.95), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            let url: URL?
            if let data = item as? Data {
                url = URL(dataRepresentation: data, relativeTo: nil)
            } else if let direct = item as? URL {
                url = direct
            } else {
                url = nil
            }
            guard let url, DataDocumentLoader.supports(url: url) else { return }
            Task { @MainActor in
                controller.loadFile(url)
            }
        }
        return true
    }
}
