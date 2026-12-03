import AppKit
import SwiftUI

struct DocxViewerView: View {
    @ObservedObject var controller: DocxViewerController
    @FocusState private var searchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            if controller.isSearchVisible {
                searchBar
            }
            if let notice = controller.statusNotice {
                noticeBanner(notice)
            }
            Divider().opacity(0.25)
            documentCanvas
        }
        .frame(minWidth: 640, minHeight: 500)
        .background(NotchPalette.surface)
        .foregroundStyle(NotchPalette.text)
        .tint(NotchPalette.accent)
        .background {
            // Hidden shortcut buttons for ⌘F / ⌘+ / ⌘- / ⌘0 / ⌘P
            Group {
                Button("") {
                    controller.isSearchVisible = true
                    searchFieldFocused = true
                }.keyboardShortcut("f", modifiers: .command)
                Button("") { controller.zoomIn() }.keyboardShortcut("+", modifiers: .command)
                Button("") { controller.zoomOut() }.keyboardShortcut("-", modifiers: .command)
                Button("") { controller.resetZoom() }.keyboardShortcut("0", modifiers: .command)
                Button("") { controller.printDocument() }.keyboardShortcut("p", modifiers: .command)
            }
            .opacity(0)
            .frame(width: 0, height: 0)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc.richtext")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(controller.url.lastPathComponent)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if case let .ready(pages) = controller.state {
                    Text("\(pages) стр.")
                        .font(.system(size: 10, weight: .medium).monospacedDigit())
                        .foregroundStyle(NotchPalette.secondary)
                }
            }

            Spacer(minLength: 8)

            Picker("Режим", selection: $controller.viewMode) {
                ForEach(DocxViewMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 148)

            HStack(spacing: 3) {
                Button(action: controller.zoomOut) {
                    Image(systemName: "minus")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Уменьшить (⌘−)")

                Button(action: controller.resetZoom) {
                    Text("\(Int((controller.zoom * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .frame(width: 40)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Сбросить масштаб (⌘0)")

                Button(action: controller.zoomIn) {
                    Image(systemName: "plus")
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Увеличить (⌘+)")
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
            .help("Поиск по документу (⌘F)")

            Button(action: controller.exportPDF) {
                Label(controller.isExportingPDF ? "PDF…" : "В PDF", systemImage: "arrow.down.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!isReady || controller.isExportingPDF)
            .help("Сохранить отформатированный PDF")

            Button(action: controller.printDocument) {
                Image(systemName: "printer")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!isReady)
            .help("Печать (⌘P)")

            Button(action: controller.revealInFinder) {
                Image(systemName: "folder")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Показать в Finder")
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
            TextField("Найти в документе…", text: $controller.searchQuery)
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

    private var documentCanvas: some View {
        ZStack {
            DocxWebViewRepresentable(controller: controller)

            switch controller.state {
            case .loading:
                VStack(spacing: 10) {
                    ProgressView().controlSize(.regular).tint(NotchPalette.accent)
                    Text("Открываю документ…")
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
                        .frame(maxWidth: 340)
                    Button("Показать в Finder", action: controller.revealInFinder)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(20)
                .background(NotchPalette.raised.opacity(0.95), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var isReady: Bool {
        if case .ready = controller.state { return true }
        return false
    }
}
