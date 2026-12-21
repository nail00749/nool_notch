import AppKit
import SwiftUI

struct FileShelfPanel: View {
    @ObservedObject var store: FileShelfStore
    var onChooseFiles: (() -> Void)?
    var onProcessFiles: (([URL]) -> Void)?
    var onRecognizeText: (([URL]) -> Void)?
    var onPreviewDocx: ((URL) -> Void)?
    var onPreviewData: ((URL) -> Void)?
    @State private var selectedIDs: Set<String> = []

    var body: some View {
        VStack(spacing: 12) {
            header

            if store.items.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(store.items) { item in
                            HStack(spacing: 6) {
                                Toggle("Выбрать \(item.url.lastPathComponent)", isOn: Binding(
                                    get: { selectedIDs.contains(item.id) },
                                    set: { if $0 { selectedIDs.insert(item.id) } else { selectedIDs.remove(item.id) } }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                FileShelfRow(
                                    item: item,
                                    onPreviewDocx: DocxDocumentLoader.supports(url: item.url) ? onPreviewDocx : nil,
                                    onPreviewData: DataDocumentLoader.supports(url: item.url) ? onPreviewData : nil,
                                    onRemove: { store.remove(item) }
                                )
                                    .contextMenu {
                                        if let onPreviewDocx, DocxDocumentLoader.supports(url: item.url) {
                                            Button("Просмотр DOCX…") { onPreviewDocx(item.url) }
                                        }
                                        if let onPreviewData, DataDocumentLoader.supports(url: item.url) {
                                            Button("\(DataDocumentLoader.previewButtonTitle(for: item.url))…") { onPreviewData(item.url) }
                                        }
                                        if let onRecognizeText, TextRecognitionService.supports(url: item.url) {
                                            Button("Распознать текст…") { onRecognizeText([item.url]) }
                                        }
                                        if let onProcessFiles {
                                            Button("Действия с файлом…") { onProcessFiles([item.url]) }
                                        }
                                    }
                            }
                        }
                    }
                    .padding(.bottom, 4)
                }
                .scrollIndicators(.hidden)
            }

            if store.isImporting {
                Label("Добавляю файлы…", systemImage: "arrow.down.doc")
                    .font(.system(size: 10, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.accent.opacity(0.85))
            }

            if let error = store.errorMessage {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.signalAmber)
                    Text(error)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button(action: store.dismissError) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(NotchButtonStyle())
                    .foregroundStyle(NotchPalette.text.opacity(0.52))
                    .accessibilityLabel("Закрыть ошибку")
                }
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.7))
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.signalAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 2)
        .frame(width: 500)
        .onChange(of: store.items.map(\.id)) { _, ids in selectedIDs.formIntersection(Set(ids)) }
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)

            Text("Файлы")
                .font(.system(size: 12, weight: .bold, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.88))

            Text("\(store.items.count)/\(FileShelfStore.maximumItemCount)")
                .font(.system(size: 10, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.42))

            Spacer(minLength: 8)

            if let onRecognizeText, !store.items.isEmpty {
                let items = selectedIDs.isEmpty ? store.items : store.items.filter { selectedIDs.contains($0.id) }
                Button { onRecognizeText(items.map(\.url)) } label: {
                    Image(systemName: "text.viewfinder").frame(width: 28, height: 28)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .disabled(items.isEmpty || !items.allSatisfy { TextRecognitionService.supports(url: $0.url) })
                .help("Распознать текст изображений и PDF")
                .accessibilityLabel("Распознать текст")
            }

            if let onProcessFiles, !store.items.isEmpty {
                Button {
                    let items = selectedIDs.isEmpty ? store.items : store.items.filter { selectedIDs.contains($0.id) }
                    onProcessFiles(items.map(\.url))
                } label: {
                    Label(selectedIDs.isEmpty ? "Действия" : "Действия (\(selectedIDs.count))", systemImage: "wand.and.stars")
                        .font(.system(size: 10, weight: .bold, design: .default))
                        .frame(minHeight: 28)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .help(selectedIDs.isEmpty ? "Обработать все файлы на полке" : "Обработать выбранные файлы")
            }

            if let onChooseFiles {
                Button(action: onChooseFiles) {
                    Label("Выбрать", systemImage: "plus")
                        .font(.system(size: 10, weight: .bold, design: .default))
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .background(NotchPalette.accent.opacity(0.14), in: Capsule())
                .accessibilityLabel("Выбрать файлы")
            }
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 46)
        .background(NotchPalette.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 25, weight: .light))
                .foregroundStyle(NotchPalette.accent)
            Text("Временная полка пуста")
                .font(.system(size: 13, weight: .semibold, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.78))
            Text("Перетащите файлы на чёлку или выберите их здесь")
                .font(.system(size: 10, weight: .medium, design: .default))
                .foregroundStyle(NotchPalette.text.opacity(0.38))
                .multilineTextAlignment(.center)
        }
    }
}

private struct FileShelfRow: View {
    let item: FileShelfItem
    var onPreviewDocx: ((URL) -> Void)?
    var onPreviewData: ((URL) -> Void)?
    let onRemove: () -> Void

    private var iconName: String {
        (try? item.url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            ? "folder.fill"
            : "doc.fill"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(NotchPalette.accent)
                .frame(width: 34, height: 34)
                .background(NotchPalette.accent.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.lastPathComponent)
                    .font(.system(size: 12, weight: .semibold, design: .default))
                    .foregroundStyle(NotchPalette.text.opacity(0.9))
                    .lineLimit(1)
                Text(item.url.deletingLastPathComponent().path)
                    .font(.system(size: 9, weight: .medium, design: .default))
                    .foregroundStyle(NotchPalette.text.opacity(0.38))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let onPreviewDocx {
                Button {
                    onPreviewDocx(item.url)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .help("Просмотр DOCX")
                .accessibilityLabel("Просмотр DOCX")
            } else if let onPreviewData {
                Button {
                    onPreviewData(item.url)
                } label: {
                    Image(systemName: "eye")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(NotchPalette.accent)
                .help(DataDocumentLoader.previewButtonTitle(for: item.url))
                .accessibilityLabel(DataDocumentLoader.previewButtonTitle(for: item.url))
            }

            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(NotchButtonStyle())
            .foregroundStyle(NotchPalette.text.opacity(0.6))
            .accessibilityLabel("Показать в Finder")

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(NotchButtonStyle())
            .foregroundStyle(NotchPalette.text.opacity(0.45))
            .accessibilityLabel("Убрать с полки")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(NotchPalette.text.opacity(0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(NotchPalette.accent.opacity(0.10), lineWidth: 0.5)
        }
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
    }
}
